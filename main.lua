-- elxosc entry point (loaded by mpv as scripts/elxosc/main.lua).
--
-- Brings up the mpv host around a Widget tree and opens the define window:
--
--   1. build the default Widget description and its explicit SlotSpec tree;
--   2. start the app, which drives the `WidgetBinding` frame loop (§9.1);
--   3. accept `define_start` / `define` / `define_end` for `define_window`
--      seconds, then seal and assemble a fresh description once.
--
-- Define contributions are assembled before the Widget tree is mounted. Runtime
-- Binding only owns mount/update/dispose and never applies contributions.

local enable = true
if not enable then
    return
end

local mp = require 'mp'

require 'elxlib_load' -- sets up elxlibs.*

local std = require 'elxlibs.std'
local mpv_app = require 'host.mpv_player_app'
local mpv_config = require 'host.mpv_config'
local mpv_locales = require 'host.mpv_locales'
local player_localizations = require 'player.src.localizations'
local mpv_config_bridge = require 'host.mpv_config_bridge'
local mpv_define = require 'host.mpv_define'
local mpv_player_context = require 'host.mpv_player_context'
local player_context = require 'player.src.context'
local player_config_schema = require 'player.src.config_schema'
local main_layout = require 'player.src.composition'

local tonumber = tonumber
local MpConfig = mpv_config.MpConfig
local MpDefine = mpv_define.MpDefine
local MpPlayerContext = mpv_player_context.MpPlayerContext
local PlayerStore = player_context.PlayerStore

local player_store = PlayerStore()
local config_host = MpConfig()
player_config_schema.register_defaults(config_host.registry)
config_host:load_initial()
local host_config_wiring = mpv_config_bridge.setup_host_configs(config_host)
local language_packs = mpv_locales.load(config_host.store)

local demo_enabled = config_host.store:get('core.demo.enabled') == true
local define_window = config_host.store:get('core.define.window') --[[@as number]]
local debug_enabled = config_host.store:get('core.debug.enabled') == true
local debug_config_sub = config_host.store:on_key('core.debug.enabled', function (event)
    debug_enabled = event.new_value == true
end, { phase = 'internal' }
)

-- == debug =================================================================

-- The entry supplies diagnostic globals used by `host/mpv_input.lua`.
function debug_msg(arg0, ...)
    if debug_enabled then
        if type(arg0) == 'function' then
            mp.msg.info('DEBUG', arg0())
        else
            mp.msg.info('DEBUG', arg0, ...)
        end
    end
end

function debug_msgf(arg0, ...)
    if debug_enabled then
        mp.msg.info('DEBUG', string.format(arg0, ...))
    end
end

-- == start =================================================================

local player_updates = MpPlayerContext(player_store)
player_updates:observe('user-data/elxosc-demo-count', function (value, current)
    return current:copy({ demo_count = tonumber(value) or 0 })
end)
player_updates:observe('user-data/elxosc-demo-event', function (value, current)
    return current:copy({ demo_event = value or 'ready' })
end)
local define = MpDefine({ player_store = player_store, config = config_host, language_packs = language_packs })
define:listen()

if demo_enabled then
    local demo_mod = require 'demo'
    define.session.modules:add('development-demo', { create_demo = demo_mod.create_content })
    define.session.modules:protect('development-demo')
    -- Reserve a starter until the initialization window closes, allowing other
    -- scripts to contribute before this local development payload is sealed.
    define.session:define_start()
    define.session:define('elxosc-demo', demo_mod.define_source)
end

local function build_app()
    return main_layout.build_app()
end

local app = mpv_app.start(build_app, {
    languages = player_localizations.create(language_packs),
    player_store = player_store,
    player_context = player_updates,
    config_store = config_host.store
})

--- Assemble the sealed contributions into a fresh application description and
--- swap it into the existing runtime tree.
local shutting_down = false
local function remount()
    if shutting_down then
        return
    end
    config_host:seal()
    if #define.translations > 0 then
        app.languages = player_localizations.with_extensions(app.languages, define.translations)
    end
    app:set_root_widget(define:assemble(main_layout.build_app_description()))
end

-- Fast path: every starter sent its `define_end`.
define.on_sealed = remount

-- Backstop: seal anyway once the window is over, so a script that forgets its
-- `define_end` cannot keep the session open (dev/design/HOST.md).
local define_timer = mp.add_timeout(define_window, function ()
    if shutting_down then
        return
    end
    if define:is_sealed() then
        return
    end
    define:close()
    remount()
    debug_msg('elxosc: define window closed')
end)

---@type fun(ev: table)
local shutdown_callback
function shutdown_callback(_event)
    shutting_down = true
    if define_timer and define_timer.kill then
        define_timer:kill()
    end
    if debug_config_sub ~= nil then
        debug_config_sub:dispose()
        debug_config_sub = nil
    end
    if host_config_wiring ~= nil and host_config_wiring.bridge ~= nil then
        host_config_wiring.bridge:dispose()
        host_config_wiring.bridge = nil
    end
    if mp.unregister_event then
        mp.unregister_event(shutdown_callback)
    end
    define:shutdown()
end
mp.register_event('shutdown', shutdown_callback)
