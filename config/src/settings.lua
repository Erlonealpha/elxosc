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
local navigation_mod = require 'src.widgets.navigation'
local schema_mod = require 'config.src.schema'
local scope_mod = require 'config.src.scope'
local store_mod = require 'config.src.store'

local ipairs = ipairs
local math = math
local pairs = pairs
local pcall = pcall
local string = string
local table = table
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
local Text = material_mod.Text
local Switch = material_mod.Switch
local Slider = material_mod.Slider
local Divider = material_mod.Divider
local FilledButton = material_mod.FilledButton
local OutlinedButton = material_mod.OutlinedButton
local TextButton = material_mod.TextButton
local AlertDialog = material_mod.AlertDialog
local show_dialog = material_mod.show_dialog
local Navigator = navigation_mod.Navigator
local NavigatorScopeClass = navigation_mod.NavigatorScope --[[@as std.class]]
local can_write = schema_mod.can_write
local ConfigWatch = scope_mod.ConfigWatch
local ConfigStore = store_mod.ConfigStore

---@class mod.config.src.settings
local M = {}

local DEFAULT_COLOR_PRESETS = { '#2196F3', '#4CAF50', '#FF9800', '#E91E63', '#9C27B0', '#F4F4F4' }

---@class config.SettingsItemDescriptor
---@field key              string
---@field label            string
---@field description?     string
---@field group            string
---@field order            number
---@field control?         string
---@field unit?            string
---@field restart_required boolean
---@field visible_when?    any
---@field choice_labels?   table<any, string>
---@field presets?         ConfigValue[]
---@field extra            table<string, any>

---@class config.SettingsGroupItem
---@field item       ConfigItem
---@field descriptor SettingsItemDescriptor

---@class config.SettingsGroup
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
    local label = type(merged.label) == 'string' and merged.label ~= '' and merged.label or humanize_key(item.key)
    local group = type(merged.group) == 'string' and merged.group ~= '' and merged.group
        or default_group_for_key(item.key)
    local order = type(merged.order) == 'number' and merged.order or 1000
    return {
        key = item.key,
        label = label,
        description = type(merged.description) == 'string' and merged.description or nil,
        group = group,
        order = order,
        control = type(merged.control) == 'string' and merged.control or nil,
        unit = type(merged.unit) == 'string' and merged.unit or nil,
        restart_required = merged.restart_required == true,
        visible_when = merged.visible_when,
        choice_labels = type(merged.choice_labels) == 'table' and merged.choice_labels or nil,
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
            local bucket = groups_map[descriptor.group]
            if bucket == nil then
                bucket = {}
                groups_map[descriptor.group] = bucket
                group_names[#group_names + 1] = descriptor.group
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
            groups[#groups + 1] = { name = name, items = bucket }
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
            spacing = 6,
            children = {
                OutlinedButton({
                    key = 'cfg-dec-' .. item.key,
                    label = '-',
                    enabled = ctx.writable,
                    on_click = function ()
                        ctx.write(quantize_number(numeric - step, item))
                    end
                }),
                Text(format_number_display(numeric, item, descriptor.unit), {
                    style = TextStyle({ font_size = 12, bold = true })
                }),
                OutlinedButton({
                    key = 'cfg-inc-' .. item.key,
                    label = '+',
                    enabled = ctx.writable,
                    on_click = function ()
                        ctx.write(quantize_number(numeric + step, item))
                    end
                })
            }
        })
    elseif item.type == 'enum' then
        local labels = descriptor.choice_labels or {}
        local current_label = labels[value] or tostring(value)
        local choices = item:get_choices() or {}
        return OutlinedButton({
            key = 'cfg-ctrl-' .. item.key,
            label = current_label,
            enabled = ctx.writable,
            on_click = function ()
                local has_nav = ctx.context ~= nil and type(ctx.context.get_inherited_widget_of_exact_type)
                        == 'function' and ctx.context:get_inherited_widget_of_exact_type(NavigatorScopeClass) ~= nil
                if not has_nav then
                    for index, choice in ipairs(choices) do
                        if choice == value then
                            local next_choice = choices[(index % #choices) + 1]
                            ctx.write(next_choice)
                            return
                        end
                    end
                    return
                end
                show_dialog(ctx.context, {
                    builder = function (dialog_context)
                        local nav = Navigator.of(dialog_context)
                        local actions = {}
                        for _, choice in ipairs(choices) do
                            local choice_text = labels[choice] or tostring(choice)
                            if choice == value then
                                actions[#actions + 1] = FilledButton({
                                    key = 'cfg-choice-' .. item.key .. '-' .. tostring(choice),
                                    label = choice_text,
                                    on_click = function ()
                                        nav:pop(choice)
                                    end
                                })
                            else
                                actions[#actions + 1] = TextButton({
                                    key = 'cfg-choice-' .. item.key .. '-' .. tostring(choice),
                                    label = choice_text,
                                    on_click = function ()
                                        nav:pop(choice)
                                    end
                                })
                            end
                        end
                        return AlertDialog({
                            title = descriptor.label,
                            content = descriptor.description or ('Select value for ' .. item.key),
                            actions = actions
                        })
                    end,
                    on_result = function (selected)
                        if selected ~= nil then
                            ctx.write(selected)
                        end
                    end
                })
            end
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
    if inspect.dirty then
        tags[#tags + 1] = status_tag('Modified', Color.rgba(0xC97A18FF))
    end
    if inspect.effective_layer == 'transient' then
        tags[#tags + 1] = status_tag('Preview', Color.rgba(0x1E88E5FF))
    end
    if descriptor.restart_required then
        tags[#tags + 1] = status_tag('Restart', Color.rgba(0x6D4C9FFF))
    end
    if inspect.access == 'readonly' then
        tags[#tags + 1] = status_tag('Readonly', Color.rgba(0x546E7AFF))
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
        style = TextStyle({ font_size = 11, color = Color.rgba(0x9CB0C8FF) })
    })

    return Container({
        key = 'cfg-row-' .. inspect.key,
        padding = EdgeInsets.symmetric(10, 6),
        color = Color.rgba(0x192434CC),
        radius = 6,
        child = Row({
            cross_alignment = 'center',
            spacing = 12,
            children = {
                Expanded(Column({
                        main_axis_size = 'min',
                        cross_alignment = 'start',
                        spacing = 2,
                        children = left_children
                    })),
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
        children[1] = Text('No configuration items registered.', {
            style = TextStyle({ font_size = 13, color = Color.rgba(0x9CB0C8FF) })
        })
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
        builder = function (store)
            local dirty = store:dirty_keys()
            local dirty_count = #dirty
            local summary = dirty_count > 0 and format('%d unsaved change(s)', dirty_count) or 'All changes saved'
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
                        label = 'Reset',
                        on_click = function ()
                            local count
                            if prefix then
                                count = store:reset_namespace(prefix, { actor = actor, source = 'reset' })
                            else
                                count = store:reset_all({ actor = actor, source = 'reset' })
                            end
                            if on_feedback then
                                on_feedback(format('Reset %d item(s)', count))
                            end
                        end
                    }),
                    OutlinedButton({
                        key = 'cfg-action-discard',
                        label = 'Discard',
                        enabled = dirty_count > 0,
                        on_click = function ()
                            local count = store:discard_unsaved({
                                actor = actor,
                                source = 'reset',
                                clear_transient = true
                            })
                            if on_feedback then
                                on_feedback(format('Discarded %d change(s)', count))
                            end
                        end
                    }),
                    FilledButton({
                        key = 'cfg-action-save',
                        label = 'Save',
                        enabled = dirty_count > 0,
                        on_click = function ()
                            local ok, err = store:save()
                            if on_feedback then
                                on_feedback(ok and 'Saved to backend' or ('Save failed: ' .. tostring(err)))
                            end
                        end
                    })
                }
            })
        end
    })
end

return M
