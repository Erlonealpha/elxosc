-- User-layer semi-embedded metadata resolver, unified settings row shell,
-- automatic type-to-control builder, manual override registry, and explicit
-- save/discard action bar. Zero mpv dependency.

---@namespace elxosc
---@using elxosc
---@using elxosc.config

local std = require 'elxlibs.std'
local color_mod = require 'src.foundation.color'
local geometry_mod = require 'src.foundation.geometry'
local text_style_mod = require 'src.text.text_style'
local widgets_mod = require 'widgets'
local material_mod = require 'material'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local schema_mod = require 'config.src.schema'
local scope_mod = require 'config.src.scope'
local store_mod = require 'config.src.store'

local ipairs = ipairs
local math = math
local pairs = pairs
local pcall = pcall
local string = string
local table = table
local tonumber = tonumber
local tostring = tostring
local type = type
local floor = math.floor
local format = string.format
local raise = std.raise
local Color = color_mod.Color
local EdgeInsets = geometry_mod.EdgeInsets
local Offset = geometry_mod.Offset
local TextStyle = text_style_mod.TextStyle
local Column = widgets_mod.Column
local Row = widgets_mod.Row
local Container = widgets_mod.Container
local SizedBox = widgets_mod.SizedBox
local Expanded = widgets_mod.Expanded
local Icon = widgets_mod.Icon
local StatefulWidget = framework_mod.StatefulWidget
local State = state_mod.State
local Text = material_mod.Text
local Switch = material_mod.Switch
local Slider = material_mod.Slider
local TextField = material_mod.TextField
local Dropdown = material_mod.Dropdown
local SegmentedButton = material_mod.SegmentedButton
local MaterialTooltip = material_mod.MaterialTooltip
local Divider = material_mod.Divider
local ButtonStyle = material_mod.ButtonStyle
local IconButton = material_mod.IconButton
local FilledButton = material_mod.FilledButton
local OutlinedButton = material_mod.OutlinedButton
local TextButton = material_mod.TextButton
local can_write = schema_mod.can_write
local MaterialLocalizations = material_mod.MaterialLocalizations
local ConfigWatch = scope_mod.ConfigWatch
local ConfigStore = store_mod.ConfigStore

---@class mod.config.src.settings
local M = {}

local DEFAULT_COLOR_PRESETS = { '#2196F3', '#4CAF50', '#FF9800', '#E91E63', '#9C27B0', '#F4F4F4' }

local STEPPER_ARROW_STYLE = ButtonStyle({
    background_color = Color.rgba(0x223045EE),
    hover_color = Color.rgba(0x314563FF),
    pressed_color = Color.rgba(0x3D557AFF),
    disabled_color = Color.rgba(0x1C253299),
    border_color = Color.rgba(0x465C7ACC),
    border_width = 1,
    radius = 3,
    padding = EdgeInsets.all(0),
    hover_scale = 1
})

---@class config._VisibleWhenTable
---@field key        string
---@field equals     any
---@field not_equals any

---@alias config._VisibleWhen
--- | fun(config.ConfigStore): boolean
--- | string
--- | config._VisibleWhenTable

---@class config.SettingsItemDescriptor
---@field key                  string
---@field label                string
---@field description?         string
---@field group_id             string
---@field group                string
---@field order                number
---@field control?             string
---@field unit?                string
---@field restart_required     boolean
---@field visible_when?        config._VisibleWhen
---@field choice_labels?       table<any, string>
---@field choice_descriptions? table<any, string>
---@field presets?             ConfigValue[]
---@field extra                table<string, any>

---@class config.SettingsGroupItem
---@field item       ConfigItem
---@field descriptor SettingsItemDescriptor

---@class config.SettingsGroup
---@field id    string
---@field name  string
---@field items SettingsGroupItem[]

---@class config.SettingsControlContext
---@field item       ConfigItem
---@field store      ConfigStore
---@field inspect    ConfigInspectEntry
---@field descriptor SettingsItemDescriptor
---@field writable   boolean
---@field write      fun(value: any): boolean, string?
---@field reset      fun(): boolean, string?
---@field context    BuildContext

---@alias config.SettingsControlBuilder fun(ctx: SettingsControlContext): Widget

---@class config._SettingsBuildOptions
---@field localize?          fun(item: ConfigItem, meta: table<string, any>, external?: table<string, any>)
---@field prefix?            string
---@field ignore_item_meta?  boolean
---@field descriptors?       table<string, table<string, any>>
---@field group_order?       string[]
---@field key_overrides?     table<string, SettingsControlBuilder>
---@field control_overrides? table<string, SettingsControlBuilder>
---@field actor?             string
---@field source?            string
---@field use_transient?     boolean
---@field on_error?          fun(key: string, err: string)

---@param key string
---@return string
local function humanize_key(key)
    local tail = key:match('([^%.]+)$') or key
    local spaced = tail:gsub('[_%-]+', ' ')
    return (spaced:gsub('^%l', string.upper))
end

---@param key string
---@return string
local function default_group_for_key(key)
    local first = key:match('^([^%.]+)') or 'general'
    if first == 'ext' then
        local scope = key:match('^ext%.([^%.]+)')
        if scope then
            return 'Extension: ' .. scope
        end
        return 'Extensions'
    end
    return (first:gsub('^%l', string.upper))
end

--- Resolve effective UI descriptor for a ConfigItem.
--- Supports ignoring embedded `item.meta` completely or overriding fields from
--- an external descriptor map so the data layer remains UI-agnostic.
---@param item    ConfigItem
---@param options _SettingsBuildOptions?
---@return SettingsItemDescriptor
function M.resolve_descriptor(item, options)
    local merged = {}
    if not (options and options.ignore_item_meta) then
        local embedded = item:get_meta()
        if embedded ~= nil then
            for field_name, field_value in pairs(embedded) do
                merged[field_name] = field_value
            end
        end
    end
    local external = options and options.descriptors and options.descriptors[item.key]
    if type(external) == 'table' then
        for field_name, field_value in pairs(external) do
            merged[field_name] = field_value
        end
    end
    local group_id = merged.group_id or merged.group
    if type(group_id) ~= 'string' or group_id == '' then
        group_id = default_group_for_key(item.key)
        if type(merged.group_key) == 'string' and merged.group_key ~= '' then
            group_id = group_id .. '::' .. merged.group_key
        end
    end
    if options and options.localize then
        options.localize(item, merged, external)
    end
    local label = type(merged.label) == 'string' and merged.label ~= '' and merged.label or humanize_key(item.key)
    local group = type(merged.group) == 'string' and merged.group ~= '' and merged.group
        or default_group_for_key(item.key)
    local order = type(merged.order) == 'number' and merged.order or 1000
    return {
        key = item.key,
        label = label,
        description = type(merged.description) == 'string' and merged.description or nil,
        group = group,
        group_id = group_id,
        order = order,
        control = type(merged.control) == 'string' and merged.control or nil,
        unit = type(merged.unit) == 'string' and merged.unit or nil,
        restart_required = merged.restart_required == true,
        visible_when = merged.visible_when,
        choice_labels = type(merged.choice_labels) == 'table' and merged.choice_labels or nil,
        choice_descriptions = type(merged.choice_descriptions) == 'table' and merged.choice_descriptions or nil,
        presets = type(merged.presets) == 'table' and merged.presets or nil,
        extra = merged
    }
end

---@param descriptor SettingsItemDescriptor
---@param store      ConfigStore
---@return boolean
function M.is_visible(descriptor, store)
    local condition = descriptor.visible_when
    if condition == nil then
        return true
    end
    if type(condition) == 'function' then
        local ok, visible = pcall(condition, store)
        return ok and visible == true
    end
    if type(condition) == 'table' and type(condition.key) == 'string' then
        if not store:has(condition.key) then
            return false
        end
        local actual = store:get(condition.key)
        if condition.equals ~= nil then
            return actual == condition.equals
        end
        if condition.not_equals ~= nil then
            return actual ~= condition.not_equals
        end
        return actual == true
    end
    return true
end

---@param store   ConfigStore
---@param options _SettingsBuildOptions?
---@return SettingsGroup[]
function M.collect_groups(store, options)
    if not std.isinstance(store, ConfigStore) then
        raise(std.TypeError('collect_groups expects a ConfigStore'))
    end
    local items = store.registry:list(options and options.prefix or nil)
    ---@type table<string, SettingsGroupItem[]>
    local groups_map = {}
    local group_names = {}
    for _, item in ipairs(items) do
        local descriptor = M.resolve_descriptor(item, options)
        if M.is_visible(descriptor, store) then
            local bucket = groups_map[descriptor.group_id]
            if bucket == nil then
                bucket = {}
                groups_map[descriptor.group_id] = bucket
                group_names[#group_names + 1] = descriptor.group_id
            end
            bucket[#bucket + 1] = { item = item, descriptor = descriptor }
        end
    end

    local order_rank = {}
    if options and type(options.group_order) == 'table' then
        for index, name in ipairs(options.group_order) do
            order_rank[name] = index
        end
    end
    table.sort(group_names, function (left, right)
        local left_rank = order_rank[left]
        local right_rank = order_rank[right]
        if left_rank ~= nil and right_rank ~= nil then
            return left_rank < right_rank
        end
        if left_rank ~= nil then
            return true
        end
        if right_rank ~= nil then
            return false
        end
        return left < right
    end)

    local groups = {}
    for _, name in ipairs(group_names) do
        local bucket = groups_map[name]
        if bucket ~= nil then
            table.sort(bucket, function (left, right)
                if left.descriptor.order ~= right.descriptor.order then
                    return left.descriptor.order < right.descriptor.order
                end
                local left_reg = store.registry:registration_index(left.item.key)
                local right_reg = store.registry:registration_index(right.item.key)
                if left_reg ~= nil and right_reg ~= nil and left_reg ~= right_reg then
                    return left_reg < right_reg
                end
                return left.item.key < right.item.key
            end)
            groups[#groups + 1] = { id = name, name = assert(bucket[1]).descriptor.group, items = bucket }
        end
    end
    return groups
end

---@param value number
---@param item  ConfigItem
---@return number
local function quantize_number(value, item)
    local result = value
    if item.step ~= nil then
        local base = item.min or 0
        local steps = floor((result - base) / item.step + 0.5)
        result = base + steps * item.step
    end
    if item.integer then
        result = floor(result + 0.5)
    end
    if item.min ~= nil and result < item.min then
        result = item.min
    end
    if item.max ~= nil and result > item.max then
        result = item.max
    end
    return result --[[@as number]]
end

---@param value number
---@param item  ConfigItem
---@param unit  string?
---@return string
local function format_number_display(value, item, unit)
    local formatted
    if item.integer or floor(value) == value then
        formatted = format('%d', floor(value + 0.5))
    else
        formatted = format('%.2f', value):gsub('0+$', ''):gsub('%.$', '')
    end
    return unit and (formatted .. unit) or formatted
end

---@param text  string
---@param color Color
---@return Widget
local function status_tag(text, color)
    return Container({
        padding = EdgeInsets.symmetric(5, 1),
        color = color,
        radius = 4,
        child = Text(text, {
            style = TextStyle({ font_size = 10, bold = true, color = Color.rgba(0xFFFFFFFF) })
        })
    })
end

---@class config._SettingsTextEditorOptions
---@field key          any?
---@field field_key    any?
---@field value        string
---@field enabled      boolean
---@field width?       number
---@field placeholder? string
---@field numeric?     boolean
---@field item         ConfigItem
---@field on_commit    fun(value: any): boolean, string?

---@class config.SettingsTextEditor: StatefulWidget
---@field field_key   any?
---@field value       string
---@field enabled     boolean
---@field width       number
---@field placeholder string
---@field numeric     boolean
---@field item        ConfigItem
---@field on_commit   fun(value: any): boolean, string?
---@overload fun(options: config._SettingsTextEditorOptions): self
local SettingsTextEditor = std.class.new('SettingsTextEditor', StatefulWidget)

---@param options config._SettingsTextEditorOptions
function SettingsTextEditor:__init(options)
    self.key = options.key
    self.field_key = options.field_key
    self.value = options.value
    self.enabled = options.enabled
    self.width = options.width or 170
    self.placeholder = options.placeholder or ''
    self.numeric = options.numeric == true
    self.item = options.item
    self.on_commit = options.on_commit
end

---@class config.SettingsTextEditorState: State
---@field widget     config.SettingsTextEditor
---@field error_text string?
---@overload fun(): self
local SettingsTextEditorState = std.class.new('SettingsTextEditorState', State)

function SettingsTextEditorState:__init()
    std.super(SettingsTextEditorState, self, State).__init(self)
    self.error_text = nil
end

---@param old_widget config.SettingsTextEditor
function SettingsTextEditorState:did_update_widget(old_widget)
    local widget = self.widget --[[@as config.SettingsTextEditor]]
    if widget.value ~= old_widget.value and self.error_text ~= nil then
        self.error_text = nil
    end
end

---@param raw string
function SettingsTextEditorState:_commit(raw)
    local widget = self.widget --[[@as config.SettingsTextEditor]]
    if widget.numeric then
        local parsed = tonumber(raw)
        if parsed == nil or parsed ~= parsed or parsed == math.huge or parsed == -math.huge then
            self:set_state(function ()
                self.error_text = 'settings.invalid_number'
            end)
            return
        end
        local quantized = quantize_number(parsed, widget.item)
        local ok, err = widget.on_commit(quantized)
        self:set_state(function ()
            self.error_text = not ok and (err or 'settings.invalid_value') or nil
        end)
        return
    end
    local ok, err = widget.on_commit(raw)
    self:set_state(function ()
        self.error_text = not ok and (err or 'settings.invalid_value') or nil
    end)
end

---@return Widget
function SettingsTextEditorState:build(context)
    local widget = self.widget --[[@as config.SettingsTextEditor]]
    local message = self.error_text
    if message == 'settings.invalid_number' or message == 'settings.invalid_value' then
        message = MaterialLocalizations.translate(context, message)
    end
    return TextField({
        key = widget.field_key,
        value = widget.value,
        enabled = widget.enabled,
        width = widget.width,
        height = 28,
        placeholder = widget.placeholder,
        error_text = message,
        on_changed = function ()
            if self.error_text ~= nil then
                self:set_state(function ()
                    self.error_text = nil
                end)
            end
        end,
        on_submitted = function (raw)
            self:_commit(raw)
        end,
        on_editing_complete = function (raw)
            if raw ~= widget.value then
                self:_commit(raw)
            end
        end
    })
end

---@return config.SettingsTextEditorState
function SettingsTextEditor:create_state()
    return SettingsTextEditorState()
end

--- Default Material control renderer per ConfigValueType.
---@param ctx SettingsControlContext
---@return Widget
function M.default_control_for(ctx)
    local item = ctx.item
    local inspect = ctx.inspect
    local descriptor = ctx.descriptor
    local value = inspect.value

    if item.type == 'boolean' then
        return Switch({
            key = 'cfg-ctrl-' .. item.key,
            value = value == true,
            enabled = ctx.writable,
            on_changed = function (next_value)
                ctx.write(next_value)
            end
        })
    elseif item.type == 'number' then
        local numeric = value --[[@as number]]
        if item.min ~= nil and item.max ~= nil then
            local divisions = nil
            if type(item.step) == 'number' and item.step > 0 then
                local raw_steps = (item.max - item.min) / item.step
                local rounded_steps = floor(raw_steps + 0.5)
                if rounded_steps >= 1 and rounded_steps <= 200 and math.abs(raw_steps - rounded_steps) < 1e-6 then
                    divisions = rounded_steps
                end
            end
            return Row({
                main_axis_size = 'min',
                cross_alignment = 'center',
                spacing = 4,
                children = {
                    SizedBox({
                        width = 132,
                        child = Slider({
                            key = 'cfg-ctrl-' .. item.key,
                            value = numeric,
                            min = item.min,
                            max = item.max,
                            divisions = divisions,
                            show_hover_indicator = true,
                            show_hover_value = true,
                            snap_hover_to_divisions = true,
                            value_formatter = function (hover_value)
                                return format_number_display(quantize_number(hover_value, item), item, descriptor.unit)
                            end,
                            on_changed = ctx.writable
                                and function (next_value)
                                    ctx.write(quantize_number(next_value, item))
                                end or nil
                        })
                    }),
                    Container({
                        key = 'cfg-readout-' .. item.key,
                        width = 42,
                        alignment = Offset(0, 0.5),
                        child = Text(format_number_display(numeric, item, descriptor.unit), {
                            style = TextStyle({ font_size = 12, bold = true, color = Color.rgba(0xDCE8F8FF) })
                        })
                    })
                }
            })
        end
        local step = item.step or 1
        return Row({
            main_axis_size = 'min',
            cross_alignment = 'center',
            spacing = 4,
            children = {
                SettingsTextEditor({
                    key = 'cfg-editor-' .. item.key,
                    field_key = 'cfg-ctrl-' .. item.key,
                    value = tostring(numeric),
                    enabled = ctx.writable,
                    width = 88,
                    numeric = true,
                    item = item,
                    on_commit = ctx.write
                }),
                Column({
                    main_axis_size = 'min',
                    cross_alignment = 'center',
                    spacing = 2,
                    children = {
                        SizedBox({
                            width = 22,
                            height = 14,
                            child = IconButton({
                                key = 'cfg-inc-' .. item.key,
                                style = STEPPER_ARROW_STYLE,
                                enabled = ctx.writable,
                                icon = Container({
                                    alignment = Offset(0.5, 0.5),
                                    child = Icon('expand_less', {
                                        size = 12,
                                        color = ctx.writable and Color.rgba(0xE6EFFCFF) or Color.rgba(0x708098AA)
                                    })
                                }),
                                on_click = ctx.writable
                                    and function ()
                                        ctx.write(quantize_number(numeric + step, item))
                                    end or nil
                            })
                        }),
                        SizedBox({
                            width = 22,
                            height = 14,
                            child = IconButton({
                                key = 'cfg-dec-' .. item.key,
                                style = STEPPER_ARROW_STYLE,
                                enabled = ctx.writable,
                                icon = Container({
                                    alignment = Offset(0.5, 0.5),
                                    child = Icon('expand_more', {
                                        size = 12,
                                        color = ctx.writable and Color.rgba(0xE6EFFCFF) or Color.rgba(0x708098AA)
                                    })
                                }),
                                on_click = ctx.writable
                                    and function ()
                                        ctx.write(quantize_number(numeric - step, item))
                                    end or nil
                            })
                        })
                    }
                })
            }
        })
    elseif item.type == 'enum' then
        local labels = descriptor.choice_labels or {}
        local descriptions = descriptor.choice_descriptions or {}
        local choices = item:get_choices() or {}
        local automatic = descriptor.control == nil and descriptor.choice_descriptions == nil
            and #choices >= 2 and #choices <= 3
        local segments = {}
        if automatic or descriptor.control == 'segmented' then
            for index, choice in ipairs(choices) do
                segments[index] = { value = choice, label = labels[choice] or tostring(choice) }
            end
        end
        local width = automatic and SegmentedButton.measure_width(ctx.context, segments) or nil
        if #segments > 0 and (not automatic or (width and width <= 232)) then
            return SegmentedButton({
                width = width,
                key = 'cfg-ctrl-' .. item.key,
                value = value,
                segments = segments,
                enabled = ctx.writable,
                on_changed = ctx.writable
                    and function (selected)
                        ctx.write(selected)
                    end or nil
            })
        end
        local dropdown_items = {}
        for index, choice in ipairs(choices) do
            dropdown_items[index] = {
                value = choice,
                label = labels[choice] or tostring(choice),
                description = descriptions[choice]
            }
        end
        return Dropdown({
            key = 'cfg-ctrl-' .. item.key,
            value = value,
            items = dropdown_items,
            enabled = ctx.writable,
            on_changed = ctx.writable
                and function (selected)
                    ctx.write(selected)
                end or nil
        })
    elseif item.type == 'color' then
        local hex = tostring(value)
        local presets = descriptor.presets or DEFAULT_COLOR_PRESETS
        local swatch_color = Color.hex(hex)
        return Row({
            main_axis_size = 'min',
            cross_alignment = 'center',
            spacing = 8,
            children = {
                Container({
                    width = 20,
                    height = 20,
                    radius = 4,
                    color = swatch_color,
                    border_color = Color.rgba(0xFFFFFF88),
                    border_width = 1
                }),
                OutlinedButton({
                    key = 'cfg-ctrl-' .. item.key,
                    label = hex,
                    enabled = ctx.writable,
                    on_click = function ()
                        for index, candidate in ipairs(presets) do
                            if candidate == hex then
                                ctx.write(presets[(index % #presets) + 1])
                                return
                            end
                        end
                        if #presets > 0 then
                            ctx.write(presets[1])
                        end
                    end
                })
            }
        })
    end

    local presets = descriptor.presets
    if presets ~= nil and #presets > 0 and ctx.writable then
        return OutlinedButton({
            key = 'cfg-ctrl-' .. item.key,
            label = tostring(value),
            enabled = ctx.writable,
            on_click = function ()
                for index, candidate in ipairs(presets) do
                    if candidate == value then
                        ctx.write(presets[(index % #presets) + 1])
                        return
                    end
                end
                ctx.write(presets[1])
            end
        })
    end
    if item.type == 'string' and ctx.writable then
        return SettingsTextEditor({
            key = 'cfg-editor-' .. item.key,
            field_key = 'cfg-ctrl-' .. item.key,
            value = tostring(value or ''),
            enabled = true,
            width = 176,
            placeholder = descriptor.label,
            numeric = false,
            item = item,
            on_commit = ctx.write
        })
    end
    return Container({
        padding = EdgeInsets.symmetric(8, 4),
        color = Color.rgba(0x263448CC),
        radius = 4,
        child = Text(tostring(value), {
            style = TextStyle({ font_size = 12, color = Color.rgba(0xC8D4E4FF) })
        })
    })
end

--- Unified row shell wrapping both automatic and manually overridden controls.
---@param ctx     SettingsControlContext
---@param control Widget
---@return Widget
function M.settings_row_shell(ctx, control)
    local inspect = ctx.inspect
    local descriptor = ctx.descriptor
    local tags = {
        Text(descriptor.label, {
            style = TextStyle({ font_size = 14, bold = true, color = Color.rgba(0xF2F6FCFF) })
        })
    }
    local preview = inspect.effective_layer == 'transient'
    local readonly = inspect.access == 'readonly'
    if inspect.dirty or preview or descriptor.restart_required or readonly then
        local tr = MaterialLocalizations.translator(ctx.context)
        if inspect.dirty then
            tags[#tags + 1] = status_tag(tr('settings.modified'), Color.rgba(0xC97A18FF))
        end
        if preview then
            tags[#tags + 1] = status_tag(tr('settings.preview'), Color.rgba(0x1E88E5FF))
        end
        if descriptor.restart_required then
            tags[#tags + 1] = status_tag(tr('settings.restart'), Color.rgba(0x6D4C9FFF))
        end
        if readonly then
            tags[#tags + 1] = status_tag(tr('settings.readonly'), Color.rgba(0x546E7AFF))
        end
    end

    local left_children = {
        Container({
            height = 22,
            alignment = Offset(0, 0.5),
            child = Row({
                main_axis_size = 'min',
                cross_alignment = 'center',
                spacing = 6,
                children = tags
            })
        })
    }
    local detail = descriptor.description or format('%s  [%s]', inspect.key, inspect.effective_layer)
    left_children[#left_children + 1] = Text(detail, {
        max_lines = 1,
        overflow = 'ellipsis',
        style = TextStyle({ font_size = 11, color = Color.rgba(0x9CB0C8FF) })
    })

    local left_column = Column({
        main_axis_size = 'min',
        cross_alignment = 'start',
        spacing = 2,
        children = left_children
    })
    local left_content = left_column
    if descriptor.description ~= nil and descriptor.description ~= '' then
        left_content = MaterialTooltip({
            message = format('%s\n%s [%s]', descriptor.description, inspect.key, inspect.effective_layer),
            wait_duration = 0.35,
            child = left_column
        })
    end

    return Container({
        key = 'cfg-row-' .. inspect.key,
        padding = EdgeInsets.symmetric(10, 6),
        color = Color.rgba(0x192434CC),
        radius = 6,
        child = Row({
            cross_alignment = 'center',
            spacing = 12,
            children = {
                Expanded(left_content),
                control
            }
        })
    })
end

--- Build a single reactive setting row that rebuilds only when `item.key` changes.
---@param item    ConfigItem
---@param store   ConfigStore
---@param options _SettingsBuildOptions?
---@return Widget
function M.build_setting_row(item, store, options)
    options = options or {}
    local actor = options.actor or 'user_ui'
    local source = options.source or 'user_ui'
    local use_transient = options.use_transient == true
    local target_layer = use_transient and 'transient' or 'user'

    return ConfigWatch({
        key = 'cfg-watch-' .. item.key,
        store = store,
        config_key = item.key,
        only_effective = false,
        builder = function (active_store, _, context)
            local descriptor = M.resolve_descriptor(item, options)
            local inspect = active_store:inspect(item.key)
            local writable = can_write(item, actor, target_layer)
            local ctx = {
                item = item,
                store = active_store,
                inspect = inspect,
                descriptor = descriptor,
                writable = writable,
                context = context,
                write = function (next_value)
                    local ok, err
                    if use_transient then
                        ok, err = active_store:set_transient(item.key, next_value, {
                            actor = actor,
                            source = source
                        })
                    else
                        ok, err = active_store:set(item.key, next_value, {
                            actor = actor,
                            source = source,
                            layer = 'user'
                        })
                    end
                    if not ok and options.on_error then
                        options.on_error(item.key, tostring(err))
                    end
                    return ok, err
                end,
                reset = function ()
                    local ok, err = active_store:reset(item.key, {
                        actor = actor,
                        source = 'reset',
                        transient_only = use_transient
                    })
                    if not ok and options.on_error then
                        options.on_error(item.key, tostring(err))
                    end
                    return ok, err
                end
            }

            local custom_builder = (options.key_overrides and options.key_overrides[item.key])
                or (descriptor.control and options.control_overrides and options.control_overrides[descriptor.control])
            local control = custom_builder and custom_builder(ctx) or M.default_control_for(ctx)
            return M.settings_row_shell(ctx, control)
        end
    })
end

---@class config.EmptySettings: StatelessWidget
---@overload fun(): self
local EmptySettings = std.class.new('EmptySettings', framework_mod.StatelessWidget)

function EmptySettings:build(context)
    return Text(MaterialLocalizations.translate(context, 'settings.empty'), {
        style = TextStyle({ font_size = 13, color = Color.rgba(0x9CB0C8FF) })
    })
end

--- Build grouped settings sections with unified headers, dividers, and rows.
---@param store   ConfigStore
---@param options _SettingsBuildOptions?
---@return Widget
function M.build_settings_sections(store, options)
    local groups = M.collect_groups(store, options)
    local children = {}
    for group_index, group in ipairs(groups) do
        if group_index > 1 then
            children[#children + 1] = Divider({ height = 8, thickness = 1 })
        end
        children[#children + 1] = Text(group.name, {
            style = TextStyle({ font_size = 13, bold = true, color = Color.rgba(0x7FC8F8FF) })
        })
        for _, entry in ipairs(group.items) do
            children[#children + 1] = M.build_setting_row(entry.item, store, options)
        end
    end
    if #children == 0 then
        children[1] = EmptySettings()
    end
    return Column({
        main_axis_size = 'min',
        cross_alignment = 'stretch',
        spacing = 6,
        children = children
    })
end

---@class config._SettingsActionBarOptions
---@field store?       ConfigStore
---@field actor?       string
---@field prefix?      string
---@field on_feedback? fun(message: string)
---@field key?         any

--- Explicit Save / Discard / Reset bar decoupled from automatic persistence.
---@param options _SettingsActionBarOptions?
---@return Widget
function M.build_action_bar(options)
    options = options or {}
    local actor = options.actor or 'user_ui'
    local prefix = options.prefix
    local on_feedback = options.on_feedback

    return ConfigWatch({
        key = options.key or 'cfg-action-bar',
        store = options.store,
        any = true,
        only_effective = false,
        builder = function (store, _, context)
            local actions = MaterialLocalizations.of(context)
            local function message(key, args)
                return actions.translate('settings.' .. key, args)
            end
            local dirty = store:dirty_keys()
            local dirty_count = #dirty
            local summary = dirty_count > 0 and message('unsaved', { count = dirty_count }) or message('clean')
            return Row({
                cross_alignment = 'center',
                spacing = 8,
                children = {
                    Expanded(Text(summary, {
                            style = TextStyle({
                                font_size = 12,
                                color = dirty_count > 0 and Color.rgba(0xFFCA7AFF) or Color.rgba(0xA7E5C4FF)
                            })
                        })),
                    TextButton({
                        key = 'cfg-action-reset',
                        label = actions.reset,
                        on_click = function ()
                            local count
                            if prefix then
                                count = store:reset_namespace(prefix, { actor = actor, source = 'reset' })
                            else
                                count = store:reset_all({ actor = actor, source = 'reset' })
                            end
                            if on_feedback then
                                on_feedback(message('reset', { count = count }))
                            end
                        end
                    }),
                    OutlinedButton({
                        key = 'cfg-action-discard',
                        label = actions.discard,
                        enabled = dirty_count > 0,
                        on_click = function ()
                            local count = store:discard_unsaved({
                                actor = actor,
                                source = 'reset',
                                clear_transient = true
                            })
                            if on_feedback then
                                on_feedback(message('discarded', { count = count }))
                            end
                        end
                    }),
                    FilledButton({
                        key = 'cfg-action-save',
                        label = actions.save,
                        enabled = dirty_count > 0,
                        on_click = function ()
                            local ok, err = store:save()
                            if on_feedback then
                                on_feedback(
                                    ok and message('saved') or message('save_failed', { error = tostring(err) })
                                )
                            end
                        end
                    })
                }
            })
        end
    })
end

return M
