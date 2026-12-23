-- Player configuration schema parity, alias compatibility, and targeted runtime
-- hot-update isolation tests.
---@namespace test.player_config
---@using elxosc
---@using elxosc.config
---@using elxosc.player

---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require 'framework'
local std = require 'elxlibs.std'
local config_mod = require 'config'
local config_scope_mod = require 'config.src.scope'
local player_config_schema = require 'player.src.config_schema'
local player_theme_mod = require 'player.src.theme'
local player_ambients = require 'player.src.ambients'
local player_app = require 'player.src.app'
local player_context = require 'player.src.context'
local player_actions = require 'player.src.actions'
local player_composition = require 'player.src.composition'
local player_auto_hide = require 'player.src.auto_hide'
local player_layout = require 'player.src.layout'
local settings_panel_mod = require 'player.src.settings_panel'
local widgets = require 'widgets'
local binding_mod = require 'src.widgets.binding'
local render_owner_mod = require 'src.render.render_owner'
local text_layout = require 'src.text.text_layout'
local constraints_mod = require 'src.layout.constraints'
local color_mod = require 'src.foundation.color'

local ConfigStore = config_mod.ConfigStore
local MemoryBackend = config_mod.MemoryBackend
local ConfigScope = config_scope_mod.ConfigScope
local PlayerThemeData = player_theme_mod.PlayerThemeData
local PlayerTheme = player_theme_mod.PlayerTheme
local PlayerApp = player_ambients.PlayerApp
local Main = player_app.Main
local DefaultApp = player_app.DefaultApp
local PlayerScope = player_context.PlayerScope
local PlayerStore = player_context.PlayerStore
local HostActions = player_actions.HostActions
local AutoHide = player_auto_hide.AutoHide
local PlayerSettingsController = settings_panel_mod.PlayerSettingsController
local PlayerSettingsScope = settings_panel_mod.PlayerSettingsScope
local PlayerSettingsOverlay = settings_panel_mod.PlayerSettingsOverlay
local PlayerSettingsPanel = settings_panel_mod.PlayerSettingsPanel
local LayoutScaleBox = widgets.LayoutScaleBox
local Stack = widgets.Stack
local StatelessWidget = widgets.StatelessWidget
local SizedBox = widgets.SizedBox
local DisplaySnapshot = widgets.DisplaySnapshot
local WidgetBinding = binding_mod.WidgetBinding
local RenderOwner = render_owner_mod.RenderOwner
local Constraints = constraints_mod.Constraints
local Color = color_mod.Color

---@class PlayerConfigFixedLayout: TextLayout
---@overload fun(): self
local FixedLayout = std.class.new('PlayerConfigFixedLayout', text_layout.TextLayout)
function FixedLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(
    FixedLayout() --[[@as TextLayout]]
)

---@param widget Widget
---@return RenderOwner owner
---@return WidgetTree binding
local function mount(widget)
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(widget, owner)
    owner:set_viewport(Constraints.tight(1280, 720))
    owner:layout()
    return owner, binding
end

---@param element Element?
---@param class   std.class
---@return Element?
local function find_element_by_widget_class(element, class)
    if element == nil then
        return nil
    end
    if std.isinstance(element.widget, class) then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_element_by_widget_class(child, class)
        if found ~= nil then
            return found
        end
    end
    return nil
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

---@param owner   RenderOwner
---@param binding WidgetTree
---@param key     any
local function tap_key(owner, binding, key)
    local el = find_by_key(binding.root_element, key)
    F.ok(el ~= nil, 'expected widget key to exist: ' .. tostring(key))
    local ro = el:first_render_object()
    F.ok(ro ~= nil, 'expected render object for key: ' .. tostring(key))
    local geometry_mod = require('src.foundation.geometry')
    local root = owner.root --[[@as RenderObject]]
    local bounds = ro
        :paint_transform_to(root)
        :transform_rect(geometry_mod.Rect.from_ltwh(0, 0, ro.size.width, ro.size.height))
    local pt = geometry_mod.Offset((bounds.left + bounds.right) * 0.5, (bounds.top + bounds.bottom) * 0.5)
    owner:dispatch_pointer('down', pt, 'left')
    owner:dispatch_pointer('up', pt, 'left')
    binding:flush_build()
    owner:layout()
end

F.section('player config: schema defaults and alias parity')

F.test('register_defaults matches PlayerThemeData defaults and is idempotent', function ()
    local store = ConfigStore()
    local registered = player_config_schema.register_defaults(store.registry)
    F.ok(#registered >= 60, 'registers complete core and player config inventory')
    local again = player_config_schema.register_defaults(store.registry)
    F.eq(#again, 0, 'second register_defaults call is a no-op')

    local baseline = PlayerThemeData()
    local derived = player_config_schema.derive_player_theme(store, baseline)
    for key, mapping in pairs(player_config_schema.THEME_KEY_MAP) do
        local expected = baseline[mapping.field]
        local actual = derived[mapping.field]
        if mapping.color then
            F.eq(actual.r, expected.r, key .. ' red channel matches baseline')
            F.eq(actual.g, expected.g, key .. ' green channel matches baseline')
            F.eq(actual.b, expected.b, key .. ' blue channel matches baseline')
            F.eq(actual.a, expected.a, key .. ' alpha channel matches baseline')
        else
            F.eq(actual, expected, key .. ' default matches PlayerThemeData baseline')
        end
    end

    F.eq(store:get('core.demo.enabled'), true, 'core.demo.enabled default')
    F.eq(store:get('core.define.window'), 0.5, 'core.define.window default')
    F.eq(store:get('core.debug.enabled'), true, 'core.debug.enabled default')
    F.eq(store:get('player.layout.scale'), 1.5, 'player.layout.scale default matches ModernX 1.5')
    F.eq(store:get('player.auto_hide.timeout'), 1.5, 'player.auto_hide.timeout default')
    F.eq(store:get('player.auto_hide.hover_zone'), 175, 'player.auto_hide.hover_zone default')
    F.eq(store:get('player.auto_hide.top_hover_zone'), 40, 'player.auto_hide.top_hover_zone default')
    F.eq(store:get('player.timeline.async_seek'), true, 'player.timeline.async_seek default')

    store:apply_raw('script_opts', { ['elxosc-timeline-async-seek'] = 'no' }, { silent = true })
    F.eq(
        store:get('player.timeline.async_seek'), false,
        'elxosc-timeline-async-seek alias maps to player.timeline.async_seek'
    )
end)

F.section('player config: targeted runtime hot-update isolation')

F.test('PlayerApp hot-updates PlayerTheme without rebuilding unrelated subtrees on non-theme keys', function ()
    local store = ConfigStore({ backend = MemoryBackend() })
    player_config_schema.register_defaults(store.registry)
    store:seal({ silent = true })

    local theme_builds = 0
    local last_accent = nil
    ---@class PlayerConfigThemeProbe: StatelessWidget
    ---@overload fun(): self
    local ThemeProbe = std.class.new('PlayerConfigThemeProbe', StatelessWidget)
    function ThemeProbe:__init() end
    function ThemeProbe:build(context)
        theme_builds = theme_builds + 1
        local pt = PlayerTheme.of(context).data
        last_accent = pt.seekbar_progress_color
        return SizedBox({ width = 10, height = 10 })
    end

    local _, binding = mount(ConfigScope({
            store = store,
            child = PlayerApp({
                display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                child = ThemeProbe()
            })
        }))
    F.eq(theme_builds, 1, 'initial theme probe build')
    local initial_expected = Color.hex('#1D96F5')
    F.eq(last_accent.r, initial_expected.r, 'initial accent matches default')

    -- Mutating non-theme keys must NOT rebuild PlayerTheme dependents
    store:set('player.auto_hide.timeout', 4.0, { actor = 'user_ui' })
    store:set('player.layout.scale', 1.75, { actor = 'user_ui' })
    store:set('core.debug.enabled', false, { actor = 'user_ui' })
    binding:flush_build()
    F.eq(theme_builds, 1, 'non-theme config changes do not rebuild PlayerTheme subtree')

    -- Mutating an appearance key hot-updates PlayerTheme cleanly
    store:set('player.appearance.seekbar_progress_color', '#4CAF50', { actor = 'user_ui' })
    binding:flush_build()
    F.eq(theme_builds, 2, 'theme config change rebuilds PlayerTheme dependent once')
    local updated_expected = Color.hex('#4CAF50')
    F.eq(last_accent.g, updated_expected.g, 'PlayerTheme reflects updated seekbar color')
    binding:dispose()
end)

F.test('Main scale and DefaultApp AutoHide hot-update live from ConfigStore', function ()
    local store = ConfigStore({ backend = MemoryBackend() })
    player_config_schema.register_defaults(store.registry)
    store:seal({ silent = true })

    local player_store = PlayerStore({
        idle_active = false,
        duration = 120,
        time_pos = 20,
        pause = false,
        fullscreen = false,
        border = true,
        title_bar = true
    })
    local opened = 0
    local actions = HostActions({
        open_settings = function ()
            opened = opened + 1
        end
    })

    local owner, binding = mount(ConfigScope({
            store = store,
            child = PlayerApp({
                display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                actions = actions,
                child = PlayerScope({
                    store = player_store,
                    child = player_composition.build_app()
                })
            })
        }))

    local scale_el = find_element_by_widget_class(
        binding.root_element,
        LayoutScaleBox --[[@as std.class]]
    )
    local auto_hide_el = find_element_by_widget_class(
        binding.root_element,
        AutoHide --[[@as std.class]]
    )
    F.ok(scale_el ~= nil, 'Main LayoutScaleBox mounted')
    F.ok(auto_hide_el ~= nil, 'DefaultApp AutoHide mounted')
    F.eq(scale_el.widget.scale.width, 1.5, 'initial Main scale is 1.5')
    F.eq(auto_hide_el.widget.timeout, 1.5, 'initial AutoHide timeout is 1.5')
    F.eq(auto_hide_el.widget.hover_zone, 175 * 1.5, 'initial AutoHide hover_zone scaled by 1.5')

    store:set('player.layout.scale', 2.0, { actor = 'user_ui' })
    binding:flush_build()
    owner:layout()
    scale_el = find_element_by_widget_class(
        binding.root_element,
        LayoutScaleBox --[[@as std.class]]
    )
    auto_hide_el = find_element_by_widget_class(
        binding.root_element,
        AutoHide --[[@as std.class]]
    )
    F.eq(scale_el.widget.scale.width, 2.0, 'Main scale hot-updated to 2.0')
    F.eq(auto_hide_el.widget.hover_zone, 175 * 2.0, 'AutoHide hover_zone hot-rescaled to 2.0')

    store:set('player.auto_hide.timeout', 5.0, { actor = 'user_ui' })
    store:set('player.auto_hide.hover_zone', 200, { actor = 'user_ui' })
    binding:flush_build()
    owner:layout()
    auto_hide_el = find_element_by_widget_class(
        binding.root_element,
        AutoHide --[[@as std.class]]
    )
    F.eq(auto_hide_el.widget.timeout, 5.0, 'AutoHide timeout hot-updated to 5.0')
    F.eq(auto_hide_el.widget.hover_zone, 200 * 2.0, 'AutoHide hover_zone hot-updated to 400')

    -- Settings button geometry is present when actions.open_settings exists and settings_button=true
    local g_with = player_layout.geometry_for('original', 1280, 720, { settings_button = true })
    local g_without = player_layout.geometry_for('original', 1280, 720, { settings_button = false })
    F.ok(g_with.right.settings ~= nil and g_with.visibility.settings == true, 'settings button visible when enabled')
    F.eq(g_without.right.settings, nil, 'settings button omitted when disabled')
    F.eq(g_with.right.fullscreen, g_without.right.fullscreen, 'existing fullscreen rect unchanged')
    F.eq(g_with.right.ontop, g_without.right.ontop, 'existing ontop rect unchanged')

    binding:dispose()
end)

F.section('player settings panel: scroll, extensions, narrow layout, save/discard/reset, ESC & lifecycle')

F.test(
    'PlayerSettingsOverlay renders categories, scrollable content, extensions, and adapts to narrow viewports',
    function ()
        local backend = MemoryBackend()
        local store = ConfigStore({ backend = backend })
        player_config_schema.register_defaults(store.registry)
        store.registry:register({
            namespace = 'ext.alpha',
            name = 'enabled',
            type = 'boolean',
            default = false,
            meta = { label = 'Alpha Feature', description = 'Extension toggle', group = 'Alpha Extension' }
        })
        store.registry:register({
            namespace = 'ext.beta',
            name = 'accent',
            type = 'color',
            default = '#2196F3',
            meta = {
                label = 'Beta Accent',
                description = 'Custom swatch override',
                group = 'Beta Extension',
                control = 'accent_swatches',
                presets = { '#2196F3', '#4CAF50', '#E91E63' }
            }
        })
        store:seal({ silent = true })

        local controller = PlayerSettingsController()
        local player_store = PlayerStore({ idle_active = false, duration = 60, time_pos = 10, pause = false })
        local owner, binding = mount(ConfigScope({
                store = store,
                child = PlayerApp({
                    display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                    child = PlayerScope({
                        store = player_store,
                        child = PlayerSettingsScope({
                            controller = controller,
                            child = Stack({
                                children = {
                                    player_composition.build_app(),
                                    PlayerSettingsOverlay({ key = 'test-settings-overlay', controller = controller })
                                }
                            })
                        })
                    })
                })
            }))

        local base_subs = store:subscription_count()
        local auto_hide_el = find_element_by_widget_class(
            binding.root_element,
            AutoHide --[[@as std.class]]
        )
        F.eq(auto_hide_el.widget.enabled, true, 'AutoHide enabled while settings closed')
        F.eq(find_by_key(binding.root_element, 'player-settings-panel'), nil, 'panel not mounted when closed')

        controller:open()
        binding:flush_build()
        owner:layout()
        F.ok(find_by_key(binding.root_element, 'player-settings-panel') ~= nil, 'panel mounted when opened')
        auto_hide_el = find_element_by_widget_class(
            binding.root_element,
            AutoHide --[[@as std.class]]
        )
        F.eq(auto_hide_el.widget.enabled, false, 'AutoHide paused while settings open')

        -- Verify all 6 built-in categories + Extensions tab exist
        F.ok(
            find_by_key(binding.root_element, 'player-settings-group-toggle-interface') ~= nil,
            'collapsible interface group toggle exists'
        )
        tap_key(owner, binding, 'player-settings-group-toggle-interface')
        for _, cat_id in ipairs(
            { 'layout', 'appearance', 'timeline', 'controls', 'auto_hide', 'advanced', 'extensions' }
        ) do
            F.ok(find_by_key(binding.root_element, 'player-settings-cat-' .. cat_id) ~= nil, 'category tab: ' .. cat_id)
        end

        -- Switch to timeline (16 items) and verify bounded scrollable extent > 0
        tap_key(owner, binding, 'player-settings-cat-timeline')
        local panel_el = find_by_key(binding.root_element, 'player-settings-panel-root')
        local panel_state = panel_el.state --[[@as player.PlayerSettingsPanelState]]
        local max_scroll = panel_state.scroll_controller:position().max_scroll_extent
        F.ok(max_scroll > 0, 'timeline category exceeds viewport height and scrolls')
        panel_state.scroll_controller:jump_to(math.min(120, max_scroll))
        binding:flush_build()
        owner:layout()
        F.ok(panel_state.scroll_controller:offset() > 0, 'scroll controller advances offset cleanly')
        local before_locale = panel_state.scroll_controller:offset()
        local before_subscriptions = store:subscription_count()
        for _, tag in ipairs({ 'zh-Hans', 'auto' }) do
            store:set('core.locale', tag, { actor = 'user_ui', source = 'user_ui' })
            binding:flush_build()
            owner:layout()
            F.eq(panel_state.active_category, 'timeline', 'locale keeps the category')
            F.eq(panel_state.scroll_controller:offset(), before_locale, 'locale keeps an in-range offset')
            F.eq(store:subscription_count(), before_subscriptions, 'no extra subscriptions on locale change')
        end

        -- Switch to appearance and click color swatch control
        tap_key(owner, binding, 'player-settings-cat-appearance')
        F.eq(panel_state.scroll_controller:offset(), 0, 'category switch resets scroll offset to 0')
        tap_key(owner, binding, 'settings-swatch-player.appearance.seekbar_progress_color-3')
        F.eq(store:get('player.appearance.seekbar_progress_color'), '#4CAF50', 'color swatch updates config live')

        -- Switch to extensions and verify unified settings row shell + accent_swatches
        tap_key(owner, binding, 'player-settings-cat-extensions')
        F.ok(find_by_key(binding.root_element, 'cfg-row-ext.alpha.enabled') ~= nil, 'extension boolean row rendered')
        F.ok(find_by_key(binding.root_element, 'cfg-row-ext.beta.accent') ~= nil, 'extension color row rendered')
        tap_key(owner, binding, 'settings-swatch-ext.beta.accent-3')
        F.eq(store:get('ext.beta.accent'), '#E91E63', 'extension swatch updates ext config live')

        -- Save via footer Save & Apply button
        tap_key(owner, binding, 'player-settings-save')
        F.eq(store:is_dirty(), false, 'Save & Apply commits dirty keys cleanly')
        F.eq(backend:snapshot()['player.appearance.seekbar_progress_color'], '#4CAF50', 'player color persisted')
        F.eq(backend:snapshot()['ext.beta.accent'], '#E91E63', 'extension color persisted')

        -- Close cleanly and verify AutoHide resumes & panel subscriptions are disposed
        controller:close()
        binding:flush_build()
        owner:layout()
        F.eq(find_by_key(binding.root_element, 'player-settings-panel'), nil, 'panel unmounted on close')
        auto_hide_el = find_element_by_widget_class(
            binding.root_element,
            AutoHide --[[@as std.class]]
        )
        F.eq(auto_hide_el.widget.enabled, true, 'AutoHide re-enabled after settings close')
        F.eq(store:subscription_count(), base_subs, 'closing panel leaves zero leaked config subscriptions')
        binding:dispose()

        -- Narrow viewport check: fits cleanly within 520x380 without overflow
        local narrow_ctrl = PlayerSettingsController()
        narrow_ctrl:open()
        local narrow_owner = RenderOwner()
        local narrow_binding = WidgetBinding.ensure_initialized():attach(ConfigScope({
                store = store,
                child = PlayerApp({
                    display = DisplaySnapshot({ width = 520, height = 380, initialized = true }),
                    child = PlayerSettingsOverlay({ controller = narrow_ctrl })
                })
            }), narrow_owner)
        narrow_owner:set_viewport(Constraints.tight(520, 380))
        narrow_owner:layout()
        local narrow_panel = find_by_key(narrow_binding.root_element, 'player-settings-panel')
        F.ok(narrow_panel ~= nil, 'narrow viewport renders settings panel')
        local ro = narrow_panel:first_render_object()
        F.ok(ro.size.width <= 520 and ro.size.height <= 380, 'panel fits within narrow 520x380 viewport')
        narrow_binding:dispose()
    end
)

F.test('translated extension sections keep independent identities and literal override precedence', function ()
    local settings = require 'config.src.settings'
    local resources = require 'player.src.localizations'
    local store = ConfigStore({ backend = MemoryBackend() })
    player_config_schema.register_defaults(store.registry)
    local delegates = {}
    for _, scope in ipairs({ 'alpha', 'beta' }) do
        store.registry:register({
            namespace = 'ext.' .. scope,
            name = 'enabled',
            type = 'boolean',
            default = false,
            meta = { group_id = scope, group = scope, group_key = 'group', label_key = 'toggle', label = 'Legacy' }
        })
        delegates[#delegates + 1] = widgets.LocalizationsDelegate({
            domain = 'extension.' .. scope,
            locales = {
                en = { group = scope, toggle = 'Enable' },
                ['zh-Hans'] = { group = '工具', toggle = '启用 ' .. scope }
            }
        })
    end
    store:seal({ silent = true })
    local controller = PlayerSettingsController()
    controller:open('extensions')
    local opts = { prefix = 'ext' }
    ---@class ExtensionSettingsProbe: StatelessWidget
    ---@overload fun(): self
    local Probe = std.class.new('ExtensionSettingsProbe', StatelessWidget)
    function Probe:build(context)
        opts.localize = resources.descriptor_resolver(context)
        return PlayerSettingsOverlay({ controller = controller })
    end
    local owner, binding = mount(ConfigScope({
            store = store,
            child = PlayerApp({
                languages = resources.with_extensions(nil, delegates),
                display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                child = Probe()
            })
        }))
    local panel = find_by_key(binding.root_element, 'player-settings-panel-root')
    local groups = settings.collect_groups(store, opts)
    local key_only = { ignore_item_meta = true, prefix = 'ext', descriptors = {} }
    for _, group in ipairs(groups) do
        key_only.descriptors[group.items[1].item.key] = { group_key = 'group' }
    end
    key_only.localize = opts.localize
    local initial_groups = settings.collect_groups(store, key_only)
    panel.state:toggle_section('extensions::alpha', groups[1])
    store:set('core.locale', 'zh-Hans', { actor = 'user_ui', source = 'user_ui' })
    binding:flush_build()
    owner:layout()
    groups = settings.collect_groups(store, opts)
    key_only.localize = opts.localize
    local translated_groups = settings.collect_groups(store, key_only)
    F.eq(#translated_groups, 2, 'key-only metadata keeps the two extension scopes separate')
    for index, group in ipairs(translated_groups) do
        F.eq(group.id, initial_groups[index].id, 'translation-only group identity retained')
        F.eq(group.name, '工具', 'group key alone supplies the title')
    end
    F.eq(#groups, 2, 'identical titles do not merge groups')
    for _, group in ipairs(groups) do
        local body = find_by_key(binding.root_element, 'player-settings-group-body-' .. group.id)
        F.eq(body.widget.expanded, group.id == 'beta', 'fold follows id')
        F.eq(group.name, '工具', 'translated title')
        F.eq(group.items[1].descriptor.label, '启用 ' .. group.id, 'domain follows extension')
    end
    local item = groups[1].items[1].item
    opts.descriptors = { [item.key] = { label = 'Custom label' } }
    F.eq(settings.resolve_descriptor(item, opts).label, 'Custom label', 'external literal wins')
    F.eq(item:get_meta().label, 'Legacy', 'registered metadata unchanged')
    binding:dispose()
    F.eq(store:subscription_count(), 0, 'language and setting subscriptions disposed')
end)

F.test('language selection preserves panel state and the stored preference across fallback', function ()
    local resources = require 'player.src.localizations'
    local catalog = resources.catalog()
    for key in pairs(catalog.en) do
        F.ok(catalog['zh-Hans'][key] ~= nil, 'missing Simplified Chinese key: ' .. key)
    end
    local languages = resources.create({
        auto = 'en',
        names = { fr = 'Français' },
        domains = {
            player = { fr = { ['download.completed'] = 'Terminé' } }
        }
    })
    local store = ConfigStore({ backend = MemoryBackend() })
    player_config_schema.register_defaults(store.registry)
    store:seal({ silent = true })
    local controller = PlayerSettingsController()
    controller:open('appearance')
    local owner, binding = mount(ConfigScope({
            store = store,
            child = PlayerApp({
                languages = languages,
                display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                child = PlayerSettingsOverlay({ controller = controller })
            })
        }))
    local function dropdown()
        binding:flush_build()
        owner:layout()
        return find_by_key(binding.root_element, 'cfg-ctrl-core.locale').widget
    end
    local state = find_by_key(binding.root_element, 'player-settings-panel-root').state
    F.eq(dropdown().value, 'auto', 'starts automatic')
    dropdown().on_changed('zh_Hans')
    F.eq(dropdown().value, 'zh-Hans', 'normalized')
    F.eq(dropdown().items[1].label, '自动', 'dropdown relabeled')
    F.eq(find_by_key(binding.root_element, 'player-settings-panel-root').state, state, 'state retained')
    F.eq(state.restart_keys['core.locale'], nil, 'no restart required')
    store:discard_unsaved({ actor = 'user_ui', source = 'reset' })
    F.eq(dropdown().value, 'auto', 'preview discarded')
    dropdown().on_changed('fr')
    F.ok(store:save(), 'save language')
    F.eq(resources.message(languages, store, 'download.completed'), 'Terminé', 'async delivery')
    F.eq(resources.message(nil, store, 'download.completed'), 'Download completed', 'uninstalled fallback')
    F.eq(store:get('core.locale'), 'fr', 'fallback does not overwrite preference')
    dropdown().on_changed('pt_BR')
    local missing = dropdown()
    F.eq(missing.items[#missing.items].label, 'pt-BR (unavailable)', 'missing preference visible')
    binding:dispose()
end)

F.test('PlayerSettingsPanel handles unsaved close guard, ESC, restart_required, Discard, and Reset', function ()
    local backend = MemoryBackend()
    local store = ConfigStore({ backend = backend })
    player_config_schema.register_defaults(store.registry)
    store:seal({ silent = true })

    local controller = PlayerSettingsController()
    controller:open('advanced')
    local owner, binding = mount(ConfigScope({
            store = store,
            child = PlayerApp({
                display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                child = PlayerSettingsOverlay({ controller = controller })
            })
        }))

    -- Modify restart_required item (core.demo.enabled)
    store:set('core.demo.enabled', false, { actor = 'user_ui', source = 'user_ui' })
    binding:flush_build()
    owner:layout()
    local panel_el = find_by_key(binding.root_element, 'player-settings-panel-root')
    local panel_state = panel_el.state --[[@as player.PlayerSettingsPanelState]]
    F.eq(panel_state.restart_keys['core.demo.enabled'], true, 'tracks modified restart_required key')

    -- Reverting the restart_required key back to its baseline clears the restart badge
    store:set('core.demo.enabled', true, { actor = 'user_ui', source = 'user_ui' })
    binding:flush_build()
    owner:layout()
    F.eq(panel_state.restart_keys['core.demo.enabled'], nil, 'reverting restart_required key clears restart badge')

    -- Re-modify and discard_unsaved -> also clears restart badge
    store:set('core.demo.enabled', false, { actor = 'user_ui', source = 'user_ui' })
    binding:flush_build()
    owner:layout()
    F.eq(panel_state.restart_keys['core.demo.enabled'], true, 're-modifying sets restart badge again')
    store:discard_unsaved({ actor = 'user_ui', source = 'reset', clear_transient = true })
    binding:flush_build()
    owner:layout()
    F.eq(panel_state.restart_keys['core.demo.enabled'], nil, 'discard_unsaved clears restart badge')

    -- Re-modify for the ESC / unsaved-dialog assertions below
    store:set('core.demo.enabled', false, { actor = 'user_ui', source = 'user_ui' })
    binding:flush_build()
    owner:layout()

    -- Press ESC while dirty -> opens unsaved-changes confirmation dialog instead of closing
    F.eq(panel_state:handle_key('ESC'), true, 'ESC handled by settings panel')
    binding:flush_build()
    owner:layout()
    F.eq(controller:is_open(), true, 'panel remains open with unsaved dialog')
    F.ok(find_by_key(binding.root_element, 'player-settings-confirm-save') ~= nil, 'unsaved confirm dialog shown')

    -- Press ESC again -> dismisses confirmation dialog first, keeping panel open
    F.eq(panel_state:handle_key('ESC'), true, 'second ESC dismisses confirmation dialog')
    binding:flush_build()
    owner:layout()
    F.eq(controller:is_open(), true, 'panel stays open after dismissing dialog')
    F.eq(find_by_key(binding.root_element, 'player-settings-confirm-save'), nil, 'dialog dismissed')

    -- Click close button -> choose Discard & Close -> restores value and closes
    tap_key(owner, binding, 'player-settings-close')
    F.ok(find_by_key(binding.root_element, 'player-settings-confirm-discard') ~= nil, 'close button triggers guard')
    tap_key(owner, binding, 'player-settings-confirm-discard')
    F.eq(controller:is_open(), false, 'Discard & Close closes panel')
    F.eq(store:get('core.demo.enabled'), true, 'Discard & Close restored default value')
    F.eq(store:is_dirty(), false, 'store clean after Discard & Close')

    -- Re-open, modify layout + advanced, test Reset Category (only layout reset) then Reset All confirmation
    controller:open('layout')
    binding:flush_build()
    owner:layout()
    store:set('player.layout.compact_mode', false, { actor = 'user_ui', source = 'user_ui' })
    store:set('core.debug.enabled', false, { actor = 'user_ui', source = 'user_ui' })
    binding:flush_build()
    owner:layout()

    tap_key(owner, binding, 'player-settings-reset-category')
    F.eq(store:get('player.layout.compact_mode'), true, 'Reset Category restored layout item')
    F.eq(store:get('core.debug.enabled'), false, 'Reset Category preserved other category item')

    tap_key(owner, binding, 'player-settings-reset-all')
    F.ok(find_by_key(binding.root_element, 'player-settings-reset-confirm') ~= nil, 'Reset All opens confirm dialog')
    tap_key(owner, binding, 'player-settings-reset-confirm')
    F.eq(store:get('core.debug.enabled'), true, 'Reset All restored all writable keys')

    -- Clean ESC closes immediately without dialog
    panel_el = find_by_key(binding.root_element, 'player-settings-panel-root')
    local clean_state = panel_el.state --[[@as player.PlayerSettingsPanelState]]
    clean_state:handle_key('ESC')
    binding:flush_build()
    owner:layout()
    F.eq(controller:is_open(), false, 'ESC closes panel immediately when clean')
    binding:dispose()
end)
