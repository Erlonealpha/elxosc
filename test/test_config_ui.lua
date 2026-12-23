-- User-layer ConfigScope targeted rebuilds, semi-embedded metadata resolution,
-- unified settings row shell, manual control overrides, and Demo ConfigShowcase.
---@namespace test.config_ui
---@using elxosc
---@using elxosc.config

---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require 'framework'
local mp_stub = require 'mp_stub'
mp_stub.install()

local std = require 'elxlibs.std'
local text_layout = require 'src.text.text_layout'
local constraints_mod = require 'src.layout.constraints'
local render_owner = require 'src.render.render_owner'
local binding_mod = require 'src.widgets.binding'
local widgets_mod = require 'widgets'
local material_mod = require 'material'
local config_mod = require 'config'
local scope_mod = require 'config.src.scope'
local settings_mod = require 'config.src.settings'
local demo_mod = require 'demo'

local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local Column = widgets_mod.Column
local Text = material_mod.Text
local Theme = material_mod.Theme
local ThemeData = material_mod.ThemeData
local ConfigStore = config_mod.ConfigStore
local MemoryBackend = config_mod.MemoryBackend
local ConfigScope = scope_mod.ConfigScope
local ConfigWatch = scope_mod.ConfigWatch

---@class ConfigUiFixedLayout: TextLayout
---@overload fun(): self
local ConfigUiFixedLayout = std.class.new('ConfigUiFixedLayout', text_layout.TextLayout)
function ConfigUiFixedLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(
    ConfigUiFixedLayout() --[[@as TextLayout]]
)

---@param widget Widget
---@return RenderOwner, WidgetTree
local function mount(widget)
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(Theme({ data = ThemeData(), child = widget }), owner)
    owner:set_viewport(Constraints.loose(900, 700))
    owner:layout()
    return owner, binding
end

---@param binding WidgetTree
local function pump(binding)
    binding:flush_build()
end

---@param element    Element?
---@param target_key any
---@return Element?
local function find_by_key(element, target_key)
    if element == nil then
        return nil
    end
    if element.widget and element.widget.key == target_key then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_by_key(child, target_key)
        if found ~= nil then
            return found
        end
    end
    return nil
end

F.section('config ui: ConfigScope targeted rebuild granularity and disposal')

F.test('ConfigWatch rebuilds only the watched subtree and cleans up subscriptions on dispose', function ()
    local store = ConfigStore()
    store.registry:register({ key = 'player.alpha', type = 'number', default = 1 })
    store.registry:register({ key = 'player.beta', type = 'number', default = 2 })
    store.registry:register({ key = 'ext.demo.gamma', type = 'boolean', default = false })

    local alpha_builds = 0
    local beta_builds = 0
    local prefix_builds = 0

    local root = ConfigScope({
        store = store,
        child = Column({
            children = {
                ConfigWatch({
                    config_key = 'player.alpha',
                    builder = function (_, value)
                        alpha_builds = alpha_builds + 1
                        return Text('alpha=' .. tostring(value))
                    end
                }),
                ConfigWatch({
                    config_key = 'player.beta',
                    builder = function (_, value)
                        beta_builds = beta_builds + 1
                        return Text('beta=' .. tostring(value))
                    end
                }),
                ConfigScope.watch_prefix('ext.demo', function (active_store)
                    prefix_builds = prefix_builds + 1
                    return Text('gamma=' .. tostring(active_store:get('ext.demo.gamma')))
                end)
            }
        })
    })

    local _, binding = mount(root)
    F.eq(alpha_builds, 1, 'initial alpha build')
    F.eq(beta_builds, 1, 'initial beta build')
    F.eq(prefix_builds, 1, 'initial prefix build')
    F.eq(store:subscription_count(), 3, 'three active UI subscriptions')

    store:set('player.alpha', 99)
    pump(binding)
    F.eq(alpha_builds, 2, 'alpha rebuilt once')
    F.eq(beta_builds, 1, 'beta did NOT rebuild')
    F.eq(prefix_builds, 1, 'ext.demo prefix did NOT rebuild')

    store:set('ext.demo.gamma', true)
    pump(binding)
    F.eq(alpha_builds, 2, 'alpha unaffected by ext.demo change')
    F.eq(prefix_builds, 2, 'ext.demo prefix rebuilt once')

    binding:dispose()
    F.eq(store:subscription_count(), 0, 'dispose released all ConfigWatch subscriptions')
end)

F.section('config ui: semi-embedded metadata, detachment, overrides and action bar')

F.test('metadata can be detached, overridden externally, filtered by visible_when and custom-rendered', function ()
    local backend = MemoryBackend()
    local store = ConfigStore({ backend = backend })
    store.registry:register_many({
        {
            key = 'player.flag',
            type = 'boolean',
            default = true,
            meta = { label = 'Embedded Flag', group = 'CustomGroup', order = 2 }
        },
        {
            key = 'player.dependent',
            type = 'number',
            default = 10,
            min = 0,
            max = 20,
            meta = {
                label = 'Dependent Number',
                group = 'CustomGroup',
                order = 1,
                visible_when = { key = 'player.flag', equals = true }
            }
        },
        {
            key = 'player.accent',
            type = 'color',
            default = '#2196F3',
            meta = { label = 'Accent', group = 'CustomGroup', order = 3, control = 'custom_chip' }
        }
    })

    local embedded_groups = settings_mod.collect_groups(store)
    F.eq(#embedded_groups, 1, 'grouped by embedded meta')
    F.eq(embedded_groups[1].name, 'CustomGroup', 'embedded group name')
    F.eq(embedded_groups[1].items[1].item.key, 'player.dependent', 'sorted by meta.order')
    F.eq(embedded_groups[1].items[1].descriptor.label, 'Dependent Number', 'embedded label')

    local detached_groups = settings_mod.collect_groups(store, {
        ignore_item_meta = true,
        descriptors = {
            ['player.flag'] = { label = 'External Label', group = 'ExternalGroup', order = 1 }
        }
    })
    local found_external = false
    for _, group in ipairs(detached_groups) do
        if group.name == 'ExternalGroup' then
            found_external = true
            F.eq(group.items[1].descriptor.label, 'External Label', 'external descriptor replaces detached meta')
        end
    end
    F.eq(found_external, true, 'detached meta uses external descriptor group')

    store:set('player.flag', false)
    local hidden_groups = settings_mod.collect_groups(store)
    F.eq(#hidden_groups[1].items, 2, 'visible_when hid player.dependent when player.flag == false')
    store:set('player.flag', true)

    local custom_called = 0
    local feedback
    local panel = ConfigScope({
        store = store,
        child = Column({
            children = {
                settings_mod.build_settings_sections(store, {
                    control_overrides = {
                        custom_chip = function (ctx)
                            custom_called = custom_called + 1
                            return Text('CHIP:' .. tostring(ctx.inspect.value), { key = 'custom-chip-widget' })
                        end
                    }
                }),
                settings_mod.build_action_bar({
                    store = store,
                    on_feedback = function (message)
                        feedback = message
                    end
                })
            }
        })
    })

    local _, binding = mount(panel)
    F.eq(custom_called, 1, 'custom control_overrides rendered inside unified shell')
    F.ok(find_by_key(binding.root_element, 'cfg-row-player.accent') ~= nil, 'wrapped in unified SettingsRowShell')
    F.ok(find_by_key(binding.root_element, 'custom-chip-widget') ~= nil, 'custom widget mounted')

    store:set('player.dependent', 15, { actor = 'user_ui', source = 'user_ui' })
    pump(binding)
    local save_btn = find_by_key(binding.root_element, 'cfg-action-save')
    F.ok(save_btn ~= nil, 'save button present')
    save_btn.widget.on_click()
    F.eq(feedback, 'Saved to backend', 'feedback uses the labels captured during build')
    F.eq(store:is_dirty(), false, 'explicit Save cleared dirty state')
    F.eq(backend:snapshot()['player.dependent'], '15', 'explicit Save persisted to backend')

    binding:dispose()
    F.eq(store:subscription_count(), 0, 'all settings row and action bar subscriptions disposed')
end)

F.test(
    'settings row keeps slider/reset layout geometry stable across value edits and meta detach keeps order',
    function ()
        local store = ConfigStore()
        store.registry:register_many({
            {
                key = 'ext.demo.zeta',
                type = 'number',
                default = 1.0,
                min = 0.5,
                max = 2.0,
                step = 0.25,
                meta = { label = 'Zeta Scale', group = 'Demo', order = 1, unit = 'x' }
            },
            {
                key = 'ext.demo.alpha',
                type = 'boolean',
                default = true,
                meta = { label = 'Alpha Flag', group = 'Demo', order = 2 }
            }
        })

        -- Detaching meta preserves registration order (zeta before alpha), not alphabetical shuffle.
        local detached = settings_mod.collect_groups(store, { ignore_item_meta = true })
        F.eq(#detached, 1, 'detached grouped by namespace')
        F.eq(detached[1].items[1].item.key, 'ext.demo.zeta', 'registration order preserved for item 1')
        F.eq(detached[1].items[2].item.key, 'ext.demo.alpha', 'registration order preserved for item 2')

        local panel = ConfigScope({
            store = store,
            child = widgets_mod.SizedBox({
                width = 560,
                child = settings_mod.build_settings_sections(store)
            })
        })
        local owner, binding = mount(panel)
        local row_before = find_by_key(binding.root_element, 'cfg-row-ext.demo.zeta')
        local slider_before = find_by_key(binding.root_element, 'cfg-ctrl-ext.demo.zeta')
        local readout_before = find_by_key(binding.root_element, 'cfg-readout-ext.demo.zeta')
        F.ok(row_before ~= nil and slider_before ~= nil and readout_before ~= nil, 'row, slider and readout mounted')
        local root_ro = owner.root --[[@as RenderObject]]
        local row_h_before = row_before:first_render_object().size.height
        local slider_ro_before = slider_before:first_render_object()
        local slider_tf_before = slider_ro_before:paint_transform_to(root_ro)
        local readout_ro_before = readout_before:first_render_object()
        local readout_tf_before = readout_ro_before:paint_transform_to(root_ro)
        local readout_w_before = readout_ro_before.size.width
        local slider_gap = readout_tf_before.tx - (slider_tf_before.tx + slider_ro_before.size.width)
        F.eq(slider_gap, 4, 'slider readout sits tightly beside slider track')

        -- Changing 1x -> 1.25x activates Modified tag + wider readout text without shifting layout.
        store:set('ext.demo.zeta', 1.25, { actor = 'user_ui', source = 'user_ui' })
        pump(binding)
        owner:layout()

        local row_after = find_by_key(binding.root_element, 'cfg-row-ext.demo.zeta')
        local slider_after = find_by_key(binding.root_element, 'cfg-ctrl-ext.demo.zeta')
        local readout_after = find_by_key(binding.root_element, 'cfg-readout-ext.demo.zeta')
        F.eq(find_by_key(binding.root_element, 'cfg-reset-ext.demo.zeta'), nil, 'per-option reset button omitted')
        local slider_tf_after = slider_after:first_render_object():paint_transform_to(root_ro)
        F.eq(row_after:first_render_object().size.height, row_h_before, 'row height stable when Modified tag appears')
        F.eq(slider_tf_after.tx, slider_tf_before.tx, 'slider X position invariant during drag/edit')
        F.eq(slider_tf_after.ty, slider_tf_before.ty, 'slider Y position invariant during drag/edit')
        F.eq(
            readout_after:first_render_object().size.width, readout_w_before,
            'readout box width fixed across 1x -> 1.25x'
        )

        binding:dispose()
    end
)

F.test('Demo ConfigShowcase mounts cleanly with ConfigScope and supports explicit save', function ()
    local backend = MemoryBackend()
    local store = ConfigStore({ backend = backend })
    local showcase = ConfigScope({
        store = store,
        child = demo_mod.ConfigShowcase({
            on_back = function ()
            end
        })
    })
    local owner, binding = mount(showcase)
    F.ok(owner.root ~= nil, 'ConfigShowcase mounted and laid out cleanly')
    F.ok(find_by_key(binding.root_element, 'demo-config-card') ~= nil, 'config card mounted')
    F.ok(find_by_key(binding.root_element, 'demo-cfg-live-banner') ~= nil, 'live ConfigWatch banner mounted')
    F.ok(find_by_key(binding.root_element, 'demo-cfg-swatch-#4CAF50') ~= nil, 'custom accent swatch mounted')
    local banner_box_on = find_by_key(binding.root_element, 'demo-cfg-live-banner-box')
    F.ok(banner_box_on ~= nil, 'live banner box mounted')
    local banner_h_on = banner_box_on:first_render_object().size.height
    local watch_elem = find_by_key(binding.root_element, 'demo-cfg-live-banner')
    local active_store = (watch_elem --[[@as any]]).state.active_store --[[@as config.ConfigStore]]
    active_store:set('ext.elxosc-demo.show_badge', false, { actor = 'user_ui', source = 'user_ui' })
    pump(binding)
    owner:layout()
    local banner_box_off = find_by_key(binding.root_element, 'demo-cfg-live-banner-box')
    F.eq(
        banner_box_off:first_render_object().size.height, banner_h_on, 'live banner height invariant when Badge toggles'
    )
    binding:dispose()
end)
