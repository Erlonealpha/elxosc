-- Regression tests for unified MPV/mpv.net settings schemas, host bridge,
-- multi-level navigation, route memory, and barrier outside-down/outside-up
-- dismiss protection.

---@using elxosc
---@using elxosc.player

local mp_stub = require 'mp_stub'
mp_stub.install()

local F = require 'test.framework'
local config_mod = require 'config'
local host_config_mod = require 'host.mpv_config'
local host_bridge_mod = require 'host.mpv_config_bridge'
local player_config_schema = require 'player.src.config_schema'
local mpv_config_schema = require 'player.src.mpv_config_schema'
local settings_panel_mod = require 'player.src.settings_panel'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local std = require 'elxlibs.std'
local text_layout = require 'src.text.text_layout'
local binding_mod = require 'src.widgets.binding'
local render_owner_mod = require 'src.render.render_owner'
local widgets_mod = require 'widgets'
local material_mod = require 'material'
local ambient_mod = require 'src.widgets.ambient'
local navigation_mod = require 'src.widgets.navigation'
local config_scope_mod = require 'config.src.scope'

local Offset = geometry.Offset
local Constraints = constraints_mod.Constraints
local Size = geometry.Size
local ConfigRegistry = config_mod.ConfigRegistry
local ConfigStore = config_mod.ConfigStore
local MemoryBackend = config_mod.MemoryBackend
local MpConfig = host_config_mod.MpConfig
local MpvConfigBridge = host_bridge_mod.MpvConfigBridge
local PlayerSettingsController = settings_panel_mod.PlayerSettingsController
local PlayerSettingsScope = settings_panel_mod.PlayerSettingsScope
local PlayerSettingsOverlay = settings_panel_mod.PlayerSettingsOverlay
local WidgetBinding = binding_mod.WidgetBinding
local RenderOwner = render_owner_mod.RenderOwner
local DisplayScope = ambient_mod.DisplayScope
local DisplaySnapshot = ambient_mod.DisplaySnapshot
local ConfigScope = config_scope_mod.ConfigScope
local Navigator = navigation_mod.Navigator
local Page = navigation_mod.Page
local Stack = widgets_mod.Stack
local Container = widgets_mod.Container
local FilledButton = material_mod.FilledButton
local AlertDialog = material_mod.AlertDialog
local show_dialog = material_mod.show_dialog

---@param path    string
---@param content string
local function write_text(path, content)
    local handle = assert(io.open(path, 'wb'))
    handle:write(content)
    handle:close()
end

---@class UnifiedSettingsFixedLayout: TextLayout
---@overload fun(): self
local FixedLayout = std.class.new('UnifiedSettingsFixedLayout', text_layout.TextLayout)
function FixedLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(
    FixedLayout() --[[@as TextLayout]]
)

---@param path string
---@return string
local function read_text(path)
    local handle = assert(io.open(path, 'rb'))
    local content = handle:read('*a')
    handle:close()
    return content
end

---@param element Element?
---@param key     any
---@return Element?
local function find_by_key(element, key)
    if element == nil then
        return nil
    end
    if element.widget ~= nil and element.widget.key == key then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_by_key(child, key)
        if found ~= nil then
            return found
        end
    end
    return nil
end

---@param owner   RenderOwner
---@param element Element
---@return Offset
local function center_of(owner, element)
    local ro = element:first_render_object()
    assert(ro ~= nil, 'expected render object')
    local root = assert(owner.root, 'expected root render object')
    local transform = assert(ro:paint_transform_to(root), 'expected transform')
    local size = ro.size
    return transform:transform_point(Offset(size.width * 0.5, size.height * 0.5))
end

---@param owner   RenderOwner
---@param binding any
---@param key     any
local function tap_key(owner, binding, key)
    local el = find_by_key(binding.root_element, key)
    F.ok(el ~= nil, 'expected widget key: ' .. tostring(key))
    local pt = center_of(owner, assert(el))
    owner:dispatch_pointer('down', pt, 'left')
    owner:dispatch_pointer('up', pt, 'left')
    binding:flush_build()
    owner:layout()
end

F.section('unified settings: mpv/mpvnet schemas, host bridge, nav & barrier')

F.test('three-tier default precedence and invalid runtime default fallback', function ()
    local registry = ConfigRegistry()
    mpv_config_schema.register_mpv_defaults(registry, {
        ['mpv.audio.volume'] = 75,
        ['hwdec'] = 'd3d11va',
        ['vo'] = 'not-a-valid-vo',
        ['mpv.playback.speed'] = 1.5
    })
    local store = ConfigStore({ registry = registry, backend = MemoryBackend() })

    -- Runtime initial value overrides static default when valid
    F.eq(store:get('mpv.audio.volume'), 75, 'runtime default overrides static default')
    F.eq(store:get('mpv.video.hwdec'), 'd3d11va', 'short-name runtime default overrides static default')
    F.eq(store:get('mpv.playback.speed'), 1.5, 'float runtime default overrides static default')
    -- Invalid runtime default safely falls back to static default
    F.eq(store:get('mpv.rendering.vo'), 'gpu', 'invalid runtime default falls back to static default')

    -- File layer overrides runtime default
    store:apply_raw('file', { ['mpv.audio.volume'] = '60' })
    F.eq(store:get('mpv.audio.volume'), 60, 'file layer overrides runtime default')
    F.eq(store:is_key_dirty('mpv.audio.volume'), false, 'file layer is not dirty')
end)

F.test('detect_mpvnet, probe_mpv_defaults, multi-backend mount & hot-apply bridge', function ()
    F.eq(host_bridge_mod.detect_mpvnet({ frontend_name = 'mpv.net' }), true, 'detects mpv.net frontend')
    F.eq(host_bridge_mod.detect_mpvnet({ frontend_name = 'MPV.NET' }), true, 'case-insensitive detection')
    F.eq(host_bridge_mod.detect_mpvnet({ frontend_name = 'mpv' }), false, 'plain mpv is not mpv.net')
    F.eq(host_bridge_mod.detect_mpvnet({ host_name = 'mpvnet.exe' }), true, 'host-name fallback detects mpvnet')

    local probed = host_bridge_mod.probe_mpv_defaults(mpv_config_schema.MPV_SPECS, {
        get_property = function (name)
            if name == 'loop-file' then
                return false
            elseif name == 'alang' then
                return { 'jpn', 'en' }
            elseif name == 'sub-color' then
                return '#80AABBCC'
            elseif name == 'volume' then
                return 88
            end
            return nil
        end
    })
    F.eq(probed['mpv.playback.loop-file'], 'no', 'boolean false normalized to enum no')
    F.eq(probed['mpv.audio.alang'], 'jpn,en', 'array alang joined to csv')
    F.eq(probed['mpv.subtitles.sub-color'], '#AABBCC80', '#AARRGGBB converted to #RRGGBBAA')
    F.eq(probed['mpv.audio.volume'], 88, 'numeric property probed directly')

    local tmp_dir = 'tmp'
    local elx_path = tmp_dir .. '/test_unified_elxosc.conf'
    local mpv_path = tmp_dir .. '/test_unified_mpv.conf'
    local mpvnet_path = tmp_dir .. '/test_unified_mpvnet.conf'
    write_text(elx_path, '# elxosc\n')
    write_text(mpv_path, '# user header\nvolume=72\nunknown-opt=keep\n\n[high-quality]\nscale=ewa_lanczos\n')
    write_text(mpvnet_path, '# mpvnet\nprocess-instance = multi\n')

    local applied = {}
    local config_host = MpConfig({ conf_path = elx_path, script_opts = {} })
    player_config_schema.register_defaults(config_host.registry)
    config_host:load_initial()
    local wiring = host_bridge_mod.setup_host_configs(config_host, {
        frontend_name = 'mpv.net',
        mpv_conf_path = mpv_path,
        mpvnet_conf_path = mpvnet_path,
        get_property = function (name)
            if name == 'volume' then
                return 95
            end
            return nil
        end,
        set_property = function (name, value)
            applied[#applied + 1] = { name = name, value = value }
            return true
        end
    })
    F.eq(wiring.is_mpvnet, true, 'setup_host_configs detected mpv.net')
    F.eq(config_host.store:get('mpv.audio.volume'), 72, 'mpv.conf file value wins over probed runtime default')
    F.eq(config_host.store:get('mpvnet.process-instance'), 'multi', 'mpvnet.conf loaded into mpvnet.*')
    F.eq(#applied, 0, 'initial load does not trigger hot-apply set_property')

    -- Hot-applicable edit triggers set_property
    config_host.store:set('mpv.audio.volume', 64, { actor = 'user_ui', source = 'user_ui' })
    F.eq(#applied, 1, 'hot-applicable mpv.* edit triggers set_property')
    F.eq(applied[1].name, 'volume', 'hot-apply targets mpv property name')
    F.eq(applied[1].value, 64, 'hot-apply passes new value')

    -- Restart-required option does NOT hot-apply
    config_host.store:set('mpv.rendering.vo', 'gpu-next', { actor = 'user_ui', source = 'user_ui' })
    F.eq(#applied, 1, 'restart_required option does not trigger hot-apply')

    -- Save writes only modified keys and preserves [profile] & unknown keys
    config_host.store:set('mpvnet.dark-mode', 'always', { actor = 'user_ui', source = 'user_ui' })
    local ok = config_host:save()
    F.eq(ok, true, 'multi-backend save succeeds')
    local saved_mpv = read_text(mpv_path)
    F.ok(saved_mpv:find('volume=64', 1, true) ~= nil, 'modified volume written to mpv.conf')
    F.ok(saved_mpv:find('vo=gpu-next', 1, true) ~= nil, 'modified vo written to mpv.conf')
    F.ok(saved_mpv:find('unknown-opt=keep', 1, true) ~= nil, 'unknown option preserved in mpv.conf')
    F.ok(saved_mpv:find('[high-quality]', 1, true) ~= nil, 'profile header preserved in mpv.conf')
    F.ok(saved_mpv:find('scale=ewa_lanczos', 1, true) ~= nil, 'profile body preserved in mpv.conf')
    local saved_mpvnet = read_text(mpvnet_path)
    F.ok(saved_mpvnet:find('dark-mode=always', 1, true) ~= nil, 'modified mpvnet option written')

    -- Dispose stops further hot-apply notifications
    wiring.bridge:dispose()
    config_host.store:set('mpv.audio.volume', 50, { actor = 'user_ui', source = 'user_ui' })
    F.eq(#applied, 1, 'disposed bridge does not call set_property')

    os.remove(elx_path)
    os.remove(mpv_path)
    os.remove(mpvnet_path)
end)

F.test('unified nav default, collapsible group, route memory & barrier outside-down/inside-up', function ()
    local registry = ConfigRegistry()
    player_config_schema.register_defaults(registry)
    mpv_config_schema.register_mpv_defaults(registry)
    mpv_config_schema.register_mpvnet_defaults(registry)
    local store = ConfigStore({ registry = registry, backend = MemoryBackend() })
    local controller = PlayerSettingsController()

    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(ConfigScope({
            store = store,
            child = DisplayScope({
                snapshot = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
                child = PlayerSettingsScope({
                    controller = controller,
                    child = Stack({
                        children = {
                            Container({ key = 'bg-canvas', width = 1280, height = 720 }),
                            PlayerSettingsOverlay({ key = 'unified-overlay', controller = controller })
                        }
                    })
                })
            })
        }), owner)
    owner:set_viewport(Constraints.tight(1280, 720))
    binding:flush_build()
    owner:layout()

    controller:open()
    binding:flush_build()
    owner:layout()

    local panel_el = find_by_key(binding.root_element, 'player-settings-panel-root')
    assert(panel_el ~= nil)
    local panel_state = panel_el.state --[[@as player.PlayerSettingsPanelState]]
    F.eq(panel_state.active_category, 'appearance', 'default first view is appearance')
    F.ok(find_by_key(binding.root_element, 'player-settings-cat-playback') ~= nil, 'mpv playback tab visible')
    F.ok(find_by_key(binding.root_element, 'player-settings-cat-mpvnet') ~= nil, 'mpv.net tab visible')
    F.eq(
        find_by_key(binding.root_element, 'player-settings-cat-timeline'), nil, 'interface children collapsed initially'
    )

    -- Hover enter + leave on nav item must clear hovered state (never lock on)
    local playback_el = assert(find_by_key(binding.root_element, 'player-settings-cat-playback'))
    local playback_state = playback_el.state --[[@as player.SettingsNavItemState]]
    local playback_pt = center_of(owner, playback_el)
    owner:dispatch_pointer('move', playback_pt)
    binding:flush_build()
    F.eq(playback_state.hovered, true, 'nav item enters hover state on pointer enter')
    owner:dispatch_pointer('move', Offset(8, 8))
    binding:flush_build()
    F.eq(playback_state.hovered, false, 'nav item clears hover state on pointer leave')

    -- Unified overlay scale reflects desktop base scale and player.layout.scale
    F.ok(player_config_schema.resolve_overlay_scale(store, 1080) >= 1.5, '1080p overlay scale >= 1.5')
    store:set('player.layout.scale', 1.8, { actor = 'user_ui', source = 'user_ui' })
    F.ok(
        player_config_schema.resolve_overlay_scale(store, 1080) >= 1.75,
        'overlay scale follows player.layout.scale on 1080p'
    )
    store:reset('player.layout.scale', { actor = 'user_ui', source = 'reset' })

    -- Expand interface group and select timeline; verify route memory across close/reopen
    tap_key(owner, binding, 'player-settings-group-toggle-interface')
    F.ok(find_by_key(binding.root_element, 'player-settings-cat-timeline') ~= nil, 'timeline visible after expand')
    tap_key(owner, binding, 'player-settings-cat-timeline')
    F.eq(panel_state.active_category, 'timeline', 'switched to timeline')

    controller:close()
    binding:flush_build()
    owner:layout()
    controller:open()
    binding:flush_build()
    owner:layout()
    local reopened_el = find_by_key(binding.root_element, 'player-settings-panel-root')
    assert(reopened_el ~= nil and reopened_el.state ~= nil)
    local reopened_state = reopened_el.state --[[@as player.PlayerSettingsPanelState]]
    F.eq(reopened_state.active_category, 'timeline', 'route memory restores last visited category')

    -- Barrier dismiss: outside-down + inside-up must NOT close
    local panel_box = find_by_key(binding.root_element, 'player-settings-panel')
    local inside_pt = center_of(owner, assert(panel_box))
    local outside_pt = Offset(8, 8)
    owner:dispatch_pointer('down', outside_pt, 'left')
    owner:dispatch_pointer('up', inside_pt, 'left')
    binding:flush_build()
    owner:layout()
    F.eq(controller:is_open(), true, 'outside-down + inside-up does not close settings panel')

    -- Outside-down + outside-up DOES close
    owner:dispatch_pointer('down', outside_pt, 'left')
    owner:dispatch_pointer('up', outside_pt, 'left')
    binding:flush_build()
    owner:layout()
    F.eq(controller:is_open(), false, 'outside-down + outside-up closes settings panel')
end)

F.test('ModalBarrier / show_dialog ignores outside-down + inside-up release', function ()
    local owner = RenderOwner()
    local dismissed = false
    local binding = WidgetBinding.ensure_initialized():attach(Navigator({
            pages = {
                Page({
                    key = 'root',
                    builder = function (ctx)
                        return Container({
                            width = 800,
                            height = 600,
                            child = FilledButton({
                                key = 'open-dialog-btn',
                                label = 'Open',
                                on_click = function ()
                                    show_dialog(ctx, {
                                        key = 'barrier-test-dialog',
                                        barrier_dismissible = true,
                                        on_result = function ()
                                            dismissed = true
                                        end,
                                        builder = function ()
                                            return AlertDialog({
                                                title = 'Confirm',
                                                content = 'Drag test'
                                            })
                                        end
                                    })
                                end
                            })
                        })
                    end
                })
            }
        }), owner)
    owner:set_viewport(Constraints.tight(800, 600))
    binding:flush_build()
    owner:layout()

    tap_key(owner, binding, 'open-dialog-btn')
    F.eq(dismissed, false, 'dialog opened')

    -- Press outside (top-left corner), release in center (inside dialog) -> must stay open
    owner:dispatch_pointer('down', Offset(6, 6), 'left')
    owner:dispatch_pointer('up', Offset(400, 300), 'left')
    binding:flush_build()
    owner:layout()
    F.eq(dismissed, false, 'dialog stays open when outside-down is released inside dialog')

    -- Press outside and release outside -> dismisses
    owner:dispatch_pointer('down', Offset(6, 6), 'left')
    owner:dispatch_pointer('up', Offset(6, 6), 'left')
    binding:flush_build()
    owner:layout()
    F.eq(dismissed, true, 'dialog dismisses when both down and up are outside')
end)
