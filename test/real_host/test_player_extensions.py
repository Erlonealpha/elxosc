"""Direct production input through both append-only player control slots."""

from pathlib import Path
import time
import wave

import pytest

from test_elxosc import wait_for_property
from direct_input import DirectInput


@pytest.mark.real_host
def test_independent_define_senders_wait_for_readiness(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    opts = tmp_path / 'config' / 'script-opts' / 'elxosc.conf'
    opts.parent.mkdir(parents=True, exist_ok=True)
    opts.write_text('core.demo.enabled=no\ncore.define.window=0.5\n', encoding='utf-8')
    legacy = tmp_path / 'legacy.lua'
    legacy.write_text("""
local mp = require 'mp'
mp.commandv('script-message-to', 'elxosc', 'define_start')
mp.commandv('script-message-to', 'elxosc', 'define', 'legacy', [[
    require('mp').set_prop('user-data/legacy-ran', 'yes')
]])
mp.commandv('script-message-to', 'elxosc', 'define_end')
""", encoding='utf-8')
    peer = tmp_path / 'peer.lua'
    peer.write_text("""
local mp = require 'mp'
local sent, replies = {}, 0
mp.register_script_message('elxosc-define-status', function (session, scope, state, address, reason)
    if scope == 'broken' and state == 'failed' and reason ~= '' then
        mp.set_property('user-data/failure', reason)
    elseif scope == 'invalid' and state == 'failed' then
        mp.set_property('user-data/rejection', reason)
    elseif scope == 'peer' and state == 'ready' then
        if not sent[session] then
            sent[session] = true
            mp.commandv('script-message-to', 'elxosc', address, 'once')
        else
            mp.commandv('script-message-to', 'elxosc', address, 'finished')
        end
        replies = replies + 1
        mp.set_property('user-data/replies', tostring(replies))
    end
end)
mp.add_timeout(0.05, function ()
    local function submit(...)
        mp.commandv('script-message-to', 'elxosc', 'define', ...)
    end
    submit('broken', "error('intentional initialization failure')")
    submit('invalid', 'invalid syntax')
    mp.commandv('script-message-to', 'elxosc', 'define_status', 'invalid')
    submit('peer', 'bad syntax')
    submit('peer', "require('mp').set_prop('user-data/delivery', 'invalid')", '{}', 'extra')
    submit('peer', "error('unexpected candidate')", '{"version":null}')
    submit('peer', [[
        local host, count = require 'mp', 0
        host.on_message(function (tag)
            if tag == 'finished' then
                host.set_prop('user-data/final-count', tostring(count))
                return
            end
            count = count + 1
            host.set_prop('user-data/delivery', tag .. count)
        end)
    ]], '{"name":"Peer","version":"1"}')
    mp.commandv('script-message-to', 'elxosc', 'elxosc-ext-peer', 'early')
end)
""", encoding='utf-8')
    with real_host_factory(f'--script={script}', f'--scripts-append={legacy}',
                           f'--scripts-append={peer}', '--force-window=yes') as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/legacy-ran', 'yes')
        wait_for_property(client, process, log, 'user-data/failure', 'initialization failed')
        wait_for_property(client, process, log, 'user-data/rejection', 'not registered')
        wait_for_property(client, process, log, 'user-data/delivery', 'once1')
        client.command('script-message-to', 'elxosc', 'define_status', 'peer')
        wait_for_property(client, process, log, 'user-data/replies', '2')
        wait_for_property(client, process, log, 'user-data/final-count', '1')
        assert client.command('get_property', 'user-data/delivery') == 'once1'


@pytest.mark.real_host
@pytest.mark.parametrize('rollback', [True, False])
def test_shared_observers_survive_consumer_release(real_host_factory, tmp_path, rollback):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = tmp_path / 'observers.lua'
    peer.write_text("""
local mp = require 'mp'
mp.register_script_message('elxosc-define-status', function (_, scope, state)
    if scope == 'consumer' then
        mp.set_property('user-data/consumer-state', state)
    end
end)
mp.add_timeout(0.05, function ()
    mp.commandv('script-message-to', 'elxosc', 'define', 'provider', [[
        local host = require 'mp'
        local props, events = 0, 0
        local function prop(_, value)
            if value == 'ping' then
                props = props + 1
                host.set_prop('user-data/prop-count', tostring(props))
            end
        end
        local function event(ev)
            if ev.args[1] == 'observer-ping' then
                events = events + 1
            elseif ev.args[1] == 'observer-end' then
                host.set_prop('user-data/counts', props .. ':' .. events)
            end
        end
        host.on_prop('user-data/observer-test', prop)
        host.on_event('client-message', event)
        mod('callbacks', { prop = prop, event = event })
    ]], '{"provides":{"modules":["callbacks"]}}')
    mp.commandv('script-message-to', 'elxosc', 'define', 'consumer', [[
        local host, shared = require('mp'), require('ext.provider.callbacks')
        local p = host.on_prop('user-data/observer-test', shared.prop)
        local e = host.on_event('client-message', shared.event)
        host.set_prop('user-data/consumer-started', 'yes')
        RELEASE
    ]], '{"requires":["ext.provider.callbacks"]}')
end)
""".replace('RELEASE', 'missing()' if rollback else 'p:dispose(); e:dispose(); p:dispose(); e:dispose()'),
                    encoding='utf-8')
    with real_host_factory(f'--script={script}', f'--scripts-append={peer}',
                           '--force-window=yes') as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/consumer-started', 'yes')
        wait_for_property(client, process, log, 'user-data/consumer-state', 'failed' if rollback else 'ready')
        client.command('set_property', 'user-data/observer-test', 'ping')
        wait_for_property(client, process, log, 'user-data/prop-count', '1')
        client.command('script-message-to', 'elxosc', 'observer-ping')
        client.command('script-message-to', 'elxosc', 'observer-end')
        wait_for_property(client, process, log, 'user-data/counts', '1:1')


@pytest.mark.real_host
@pytest.mark.parametrize('mode, location, query', [
    ('normal', 'tool', 'manager'), ('manager-first', 'tool', 'manager'),
    ('replace', 'popup', 'manager'), ('absent', 'popup', 'local'),
    ('failed', 'popup', 'local'), ('api-v2', 'tool', 'local'), ('slot-v2', 'popup', 'manager'),
])
def test_search_composition(real_host_factory, tmp_path, mode, location, query):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = Path(__file__).with_name('search_composition.lua')
    opts = tmp_path / 'config' / 'script-opts' / 'elxosc.conf'
    opts.parent.mkdir(parents=True, exist_ok=True)
    opts.write_text('core.demo.enabled=no\ncore.define.window=0.5\n', encoding='utf-8')
    media = tmp_path / 'search.wav'
    with wave.open(str(media), 'wb') as stream:
        stream.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f'--script={script}', f'--scripts-append={peer}', f'--script-opts=search-case={mode}',
                           '--force-window=yes', '--geometry=1280x720', direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/search-builds', location + ':1')
        client.command('set_property', 'pause', True)
        client.command('loadfile', str(media))
        wait_for_property(client, process, log, 'idle-active', False)
        dims = client.command('get_property', 'osd-dimensions')
        with DirectInput(process, client) as pointer:
            x, y = 118, 118
            if location == 'popup':
                trigger = int(dims['w'] - 172 * 1.5)
                pointer.move(trigger, int(dims['h'] - 40 * 1.5))
                time.sleep(0.35)
                # One short row: 120px popup, 10px padding and a 24px trailing cell.
                x, y = int(trigger + 38 * 1.5), int(dims['h'] - 80 * 1.5)
            pointer.move(x, y)
            time.sleep(0.15)
            pointer.click(x, y)
            wait_for_property(client, process, log, 'user-data/search-result', query + ':1')
            assert client.command('get_property', 'user-data/search-builds') == location + ':1'


@pytest.mark.real_host
def test_retried_scope_cannot_replace_settings_receiver(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = tmp_path / 'settings_peer.lua'
    peer.write_text("""
local mp = require 'mp'
local scope = 'elxosc-settings'
mp.register_script_message('elxosc-define-status', function (_, name, state, address)
    if name == scope and state == 'ready' then
        mp.set_property('user-data/settings-address', address)
        mp.commandv('script-message-to', 'elxosc', address, 'ready')
    end
end)
mp.add_timeout(0.05, function ()
    mp.commandv('script-message-to', 'elxosc', 'define', scope, [[
        local host = require 'mp'
        host.on_message(function () host.set_prop('user-data/settings-delivery', 'stale') end)
        host.set_prop('user-data/settings-first', 'installed')
        error('retry this receiver')
    ]])
    mp.commandv('script-message-to', 'elxosc', 'define', scope, [[
        local host, count = require 'mp', 0
        host.on_message(function (tag)
            count = count + 1
            host.set_prop('user-data/settings-delivery', tag .. count)
        end)
    ]])
end)
""", encoding='utf-8')
    with real_host_factory(f'--script={script}', f'--scripts-append={peer}',
                           '--force-window=yes') as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/settings-first', 'installed')
        wait_for_property(client, process, log, 'user-data/settings-address', 'elxosc-ext-elxosc-settings')
        wait_for_property(client, process, log, 'user-data/settings-delivery', 'ready1')
        client.command('script-message', 'elxosc-settings', 'timeline')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'true')
        client.command('script-message', 'elxosc-settings-close')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'false')
        assert client.command('get_property', 'user-data/settings-delivery') == 'ready1'


@pytest.mark.real_host
def test_required_provider_recovers_without_blocking_independent_controls(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = tmp_path / 'required.lua'
    peer.write_text("""
local mp = require 'mp'
local function submit(...)
    mp.commandv('script-message-to', 'elxosc', 'define', ...)
end
mp.register_script_message('elxosc-define-status', function (_, name, state, address, reason)
    if name == 'blocked' then
        mp.set_property('user-data/blocked-status', state .. ':' .. reason)
    end
end)
mp.add_timeout(0.05, function ()
    mp.set_property('user-data/blocked-ran', 'no')
    submit('blocked', [[require('mp').set_prop('user-data/blocked-ran', 'yes')]], '{"requires":["ext.broken.api"]}')
    submit('consumer', [[
        require('mp').set_prop('user-data/received', require('ext.retry.api').value)
    ]], '{"requires":["ext.retry.api"]}')
    local spec = '{"provides":{"modules":["api"]}}'
    local bad = [[
        mod('api', { value = 'stale' })
        require('config').register({ key = 'ext.invalid.n', type = 'number', default = 2, storage = 'missing' })
        require('mp').set_prop('user-data/bad-ran', 'yes')
    ]]
    submit('broken', bad, spec)
    submit('retry', bad, spec)
    submit('retry', "mod('api', { value = 'fresh' })", spec)
    submit('free', [[
        local host, cfg = require('mp'), require('config')
        bind('player.controls.left', require('player').PlayerControlButton({
            icon = 'toggle_on',
            on_click = function () host.set_prop('user-data/free-click', tostring(cfg.is_sealed())) end
        }))
    ]])
end)
""", encoding='utf-8')
    media = tmp_path / 'dependencies.wav'
    with wave.open(str(media), 'wb') as stream:
        stream.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f'--script={script}', f'--scripts-append={peer}', '--force-window=yes',
                           '--geometry=1920x1080', direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/bad-ran', 'yes')
        wait_for_property(client, process, log, 'user-data/received', 'fresh')
        wait_for_property(client, process, log, 'user-data/blocked-status',
                          'failed:blocked by broken: initialization failed')
        client.command('set_property', 'pause', True)
        client.command('loadfile', str(media))
        wait_for_property(client, process, log, 'idle-active', False)
        height = client.command('get_property', 'osd-dimensions')['h']
        with DirectInput(process, client) as pointer:
            x, y = int(268 * 1.5), int(height - 40 * 1.5)
            pointer.move(x, y)
            time.sleep(0.15)
            pointer.click(x, y)
            wait_for_property(client, process, log, 'user-data/free-click', 'true')
        assert client.command('get_property', 'user-data/blocked-ran') == 'no'


@pytest.mark.real_host
def test_left_and_right_appended_buttons_receive_direct_clicks(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = tmp_path / 'extension_buttons.lua'
    peer.write_text(
        "local mp = require 'mp'\n"
        "local code = [[\n"
        "local defaults_are_minimal = Text == nil and Button == nil and Color == nil "
        "and Widget == nil and PlayerScope == nil and SlotSpec == nil "
        "and new_widget ~= nil and new_state ~= nil\n"
        "local host = require('mp')\n"
        "local player = require('player')\n"
        "local standard = require('std')\n"
        "local utils_work = type(standard.class.new) == 'function' "
        "and std == nil and rawequal(standard.class, import_as('std').class) "
        "and tostring(math.floor(tonumber('2.8'))) == '2' "
        "and table.concat({ 'a', 'b' }, ',') == 'a,b'\n"
        "local stack = import_as('render.stack')\n"
        "local widgets = import_as('material.slider')\n"
        "local context = import_as('player.context')\n"
        "local base = import_as('widgets.framework')\n"
        "local painting = import_as('painting.canvas')\n"
        "local exports = import_as('export').new()\n"
        "exports.export('peer.controls', { button = player.PlayerControlButton })\n"
        "import('render.stack')\n"
        "host.set_prop('user-data/extensions-modules', "
        "(defaults_are_minimal and utils_work and stack.RenderStack == RenderStack and widgets.Slider ~= nil "
        "and context.PlayerStore == player.PlayerStore and base.Widget ~= nil "
        "and painting.Canvas ~= nil and exports.get('peer.controls').button == player.PlayerControlButton) "
        "and 'true' or 'false')\n"
        "bind('player.controls.left', player.PlayerControlButton({ icon = 'toggle_off', "
        "on_click = function() host.set_prop('user-data/extensions-left', 'first') end }))\n"
        "bind('player.controls.left', player.PlayerControlButton({ icon = 'toggle_on', "
        "on_click = function() host.set_prop('user-data/extensions-left', 'second') end }))\n"
        "bind('player.controls.right', player.PlayerControlButton({ icon = 'toggle_off', "
        "on_click = function() host.set_prop('user-data/extensions-right', 'first') end }))\n"
        "bind('player.controls.right', player.PlayerControlButton({ icon = 'toggle_on', "
        "on_click = function() host.set_prop('user-data/extensions-right', 'second') end }))\n"
        "]]\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_start')\n"
        "mp.commandv('script-message-to', 'elxosc', 'define', 'extension-buttons', code)\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_end')\n",
        encoding='utf-8',
    )
    media = tmp_path / 'extensions.wav'
    with wave.open(str(media), 'wb') as stream:
        stream.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f'--script={script}', f'--scripts-append={peer}', '--force-window=yes',
                           '--geometry=1920x1080', direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        wait_for_property(client, process, log, 'user-data/extensions-modules', 'true')
        client.command('set_property', 'pause', True)
        client.command('loadfile', str(media))
        wait_for_property(client, process, log, 'idle-active', False)
        dimensions = client.command('get_property', 'osd-dimensions')
        width, height = dimensions['w'], dimensions['h']
        with DirectInput(process, client) as pointer:
            y = int(height - 40 * 1.5)
            # 80px volume slider ends at 235; left controls start at 268.
            # Right-to-left: fullscreen(37), ontop(82), settings(127),
            # extension_popup trigger(172), then peer right buttons(217, 262).
            for x, property_name, expected in (
                (268 * 1.5, 'user-data/extensions-left', 'first'),
                (313 * 1.5, 'user-data/extensions-left', 'second'),
                (width - 217 * 1.5, 'user-data/extensions-right', 'first'),
                (width - 262 * 1.5, 'user-data/extensions-right', 'second'),
            ):
                pointer.move(int(x), y)
                time.sleep(0.15)
                pointer.click(int(x), y)
                wait_for_property(client, process, log, property_name, expected)


@pytest.mark.real_host
def test_define_extension_standard_controls_panel_lifecycle(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = tmp_path / 'extension_panel.lua'
    peer.write_text(
        "local mp = require 'mp'\n"
        "local code = [[\n"
        "local host = require('mp')\n"
        "local player = require('player')\n"
        "local material = import_as('material')\n"
        "local widgets = import_as('widgets')\n"
        "local identity_ok = material.Divider ~= nil and material.ListTile ~= nil "
        "and material.Checkbox ~= nil and material.Switch ~= nil "
        "and material.CheckboxListTile ~= nil and material.SwitchListTile ~= nil "
        "and material.Card ~= nil and material.Badge ~= nil "
        "and material.FilledButton ~= nil and material.Dialog ~= nil "
        "and material.AlertDialog ~= nil and material.show_dialog ~= nil "
        "and widgets.OverflowBar == material.OverflowBar "
        "and Divider == nil and Switch == nil and OverflowBar == nil\n"
        "host.set_prop('user-data/sc-identity', identity_ok and 'true' or 'false')\n"
        "local panel_state = nil\n"
        "local PanelState = new_state('ScPanelState')\n"
        "function PanelState:init_state()\n"
        "    self.open = false\n"
        "    self.dark = true\n"
        "    self.loop = false\n"
        "    panel_state = self\n"
        "    host.set_prop('user-data/sc-panel-open', 'false')\n"
        "end\n"
        "function PanelState:dispose()\n"
        "    if panel_state == self then panel_state = nil end\n"
        "end\n"
        "function PanelState:build()\n"
        "    if not self.open then\n"
        "        return widgets.SizedBox.shrink()\n"
        "    end\n"
        "    return widgets.Stack({\n"
        "        children = {\n"
        "            widgets.Positioned({\n"
        "                right = 24,\n"
        "                bottom = 140,\n"
        "                width = 300,\n"
        "                child = material.Card({\n"
        "                    child = widgets.Column({\n"
        "                        main_axis_size = 'min',\n"
        "                        cross_alignment = 'stretch',\n"
        "                        children = {\n"
        "                            material.ListTile({\n"
        "                                title = 'Extension Panel',\n"
        "                                trailing = material.Badge({ count = 3 })\n"
        "                            }),\n"
        "                            material.Divider({ height = 8 }),\n"
        "                            material.SwitchListTile({\n"
        "                                title = 'Dark Mode',\n"
        "                                value = self.dark,\n"
        "                                on_changed = function(v)\n"
        "                                    self:set_state(function() self.dark = v end)\n"
        "                                end\n"
        "                            }),\n"
        "                            material.CheckboxListTile({\n"
        "                                title = 'Loop File',\n"
        "                                value = self.loop,\n"
        "                                on_changed = function(v)\n"
        "                                    self:set_state(function() self.loop = v == true end)\n"
        "                                end\n"
        "                            }),\n"
        "                            material.OverflowBar({\n"
        "                                spacing = 8,\n"
        "                                alignment = 'end',\n"
        "                                children = {\n"
        "                                    material.FilledButton.tonal({\n"
        "                                        label = 'Close',\n"
        "                                        on_tap = function()\n"
        "                                            self:set_state(function()\n"
        "                                                self.open = false\n"
        "                                                host.set_prop('user-data/sc-panel-open', 'false')\n"
        "                                            end)\n"
        "                                        end\n"
        "                                    })\n"
        "                                }\n"
        "                            })\n"
        "                        }\n"
        "                    })\n"
        "                })\n"
        "            })\n"
        "        }\n"
        "    })\n"
        "end\n"
        "local PanelHost = new_widget('ScPanelHost')\n"
        "function PanelHost:create_state() return PanelState() end\n"
        "bind('app.extension', PanelHost())\n"
        "bind('player.controls.right', player.PlayerControlButton({\n"
        "    icon = 'tune',\n"
        "    tooltip = 'Extension Panel',\n"
        "    on_click = function()\n"
        "        if panel_state ~= nil then\n"
        "            panel_state:set_state(function()\n"
        "                panel_state.open = not panel_state.open\n"
        "                host.set_prop('user-data/sc-panel-open', panel_state.open and 'true' or 'false')\n"
        "            end)\n"
        "        end\n"
        "    end\n"
        "}))\n"
        "]]\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_start')\n"
        "mp.commandv('script-message-to', 'elxosc', 'define', 'extension-panel', code)\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_end')\n",
        encoding='utf-8',
    )
    media = tmp_path / 'panel.wav'
    with wave.open(str(media), 'wb') as stream:
        stream.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f'--script={script}', f'--scripts-append={peer}', '--force-window=yes',
                           '--geometry=1920x1080', direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        wait_for_property(client, process, log, 'user-data/sc-identity', 'true')
        wait_for_property(client, process, log, 'user-data/sc-panel-open', 'false')
        client.command('set_property', 'pause', True)
        client.command('loadfile', str(media))
        wait_for_property(client, process, log, 'idle-active', False)
        dimensions = client.command('get_property', 'osd-dimensions')
        width, height = dimensions['w'], dimensions['h']
        with DirectInput(process, client) as pointer:
            y = int(height - 40 * 1.5)
            # Right-to-left: fullscreen(37), ontop(82), settings(127),
            # extension_popup trigger(172), peer right button(217).
            x = int(width - 217 * 1.5)
            pointer.move(x, y)
            time.sleep(0.15)
            pointer.click(x, y)
            wait_for_property(client, process, log, 'user-data/sc-panel-open', 'true')
            time.sleep(0.2)
            pointer.click(x, y)
            wait_for_property(client, process, log, 'user-data/sc-panel-open', 'false')


@pytest.mark.real_host
def test_define_extension_config_lifecycle_and_demo_showcase(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    config_dir = tmp_path / 'config'
    conf_file = config_dir / 'script-opts' / 'elxosc.conf'
    conf_file.parent.mkdir(parents=True, exist_ok=True)
    conf_file.write_text(
        '# kept real-host comment\n'
        '\n'
        'ext.cfgpeer.count=4\n'
        'ext.cfgpeer.color=#00AAFF\n'
        'bogus.conf.key=1\n',
        encoding='utf-8',
    )
    peer = tmp_path / 'extension_config.lua'
    peer.write_text(
        "local mp = require 'mp'\n"
        "local code = [[\n"
        "local host = require('mp')\n"
        "local cfg = require('config')\n"
        "cfg.register_many({\n"
        "    { key = 'ext.cfgpeer.count', type = 'number', integer = true, default = 1, access = 'owner' },\n"
        "    { key = 'ext.cfgpeer.color', type = 'color', default = '#FFFFFF', access = 'public' }\n"
        "})\n"
        "cfg.on_prefix('ext.cfgpeer', function(ev)\n"
        "    host.set_prop('user-data/cfgpeer-last', ev.key .. '=' .. tostring(ev.new_value))\n"
        "end)\n"
        "host.on_message(function(action)\n"
        "    if action == 'inspect' then\n"
        "        host.set_prop('user-data/cfgpeer-count', tostring(cfg.get('ext.cfgpeer.count')))\n"
        "        host.set_prop('user-data/cfgpeer-color', tostring(cfg.get('ext.cfgpeer.color')))\n"
        "        local ok = pcall(cfg.register, { key = 'ext.cfgpeer.late', type = 'boolean', default = false })\n"
        "        host.set_prop('user-data/cfgpeer-post-seal-blocked', ok and 'false' or 'true')\n"
        "    elseif action == 'save' then\n"
        "        cfg.set('ext.cfgpeer.color', '#FF8800')\n"
        "        local saved = cfg.save()\n"
        "        host.set_prop('user-data/cfgpeer-saved', saved and 'true' or 'false')\n"
        "    end\n"
        "end)\n"
        "]]\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_start')\n"
        "mp.commandv('script-message-to', 'elxosc', 'define', 'cfgpeer', code)\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_end')\n",
        encoding='utf-8',
    )
    with real_host_factory(
        f'--script={script}',
        f'--scripts-append={peer}',
        '--force-window=yes',
        '--geometry=1280x720',
        '--script-opts=elxosc.ext.cfgpeer.count=9,elxosc-unknown-opt=1,other-script=ok',
    ) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        client.command('script-message-to', 'elxosc', 'elxosc-ext-cfgpeer', 'inspect')
        wait_for_property(client, process, log, 'user-data/cfgpeer-count', '9')
        wait_for_property(client, process, log, 'user-data/cfgpeer-color', '#00AAFF')
        wait_for_property(client, process, log, 'user-data/cfgpeer-post-seal-blocked', 'true')

        client.command('script-message-to', 'elxosc', 'elxosc-ext-cfgpeer', 'save')
        wait_for_property(client, process, log, 'user-data/cfgpeer-saved', 'true')
        wait_for_property(client, process, log, 'user-data/cfgpeer-last', 'ext.cfgpeer.color=#FF8800')

        client.command('script-message', 'elxosc-demo-open')
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'true')
        wait_for_property(client, process, log, 'user-data/elxosc-demo-route', 'home')
        client.command('script-message', 'elxosc-demo', 'config')
        wait_for_property(client, process, log, 'user-data/elxosc-demo-route', 'config-showcase')

    on_disk = conf_file.read_text(encoding='utf-8')
    assert '# kept real-host comment' in on_disk
    assert 'ext.cfgpeer.color=#FF8800' in on_disk
    assert 'bogus.conf.key=1' in on_disk
    host_log = log.read_text(encoding='utf-8', errors='replace')
    assert "ignoring unknown config key 'bogus.conf.key'" in host_log
    assert "ignoring unknown config key 'elxosc-unknown-opt'" in host_log
    assert "ignoring unknown config key 'other-script'" not in host_log


def test_demo_scrollable_showcase_real_host(real_host_factory):
    script = Path(__file__).parents[2] / 'main.lua'
    with real_host_factory(
        f'--script={script}',
        '--force-window=yes',
        '--geometry=1280x720',
    ) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        client.command('script-message', 'elxosc-demo-open')
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'true')
        wait_for_property(client, process, log, 'user-data/elxosc-demo-route', 'home')
        client.command('script-message', 'elxosc-demo', 'scroll')
        wait_for_property(client, process, log, 'user-data/elxosc-demo-route', 'scrollable-showcase')
        bindings = client.command('get_property', 'input-bindings')
        assert any(
            b.get('section', '').startswith('elxosc-wheel') and b.get('key') == 'WHEEL_DOWN'
            for b in (bindings or [])
        ), 'expected active elxosc-wheel binding for scrollable showcase'


def test_define_extension_config_storage_routing_real_host(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    config_dir = tmp_path / 'config'
    script_opts = config_dir / 'script-opts'
    script_opts.mkdir(parents=True, exist_ok=True)

    elxosc_conf = script_opts / 'elxosc.conf'
    elxosc_conf.write_text('# default elxosc conf\n', encoding='utf-8')

    mpv_conf = config_dir / 'mpv.conf'
    mpv_conf.write_text(
        '# user mpv conf\nfullscreen\nvolume=72\nhwdec=auto\n\n[profile-demo]\nvolume=40\n',
        encoding='utf-8',
    )

    ext_conf = script_opts / 'routep.conf'
    ext_conf.write_text('accent=#112233\n', encoding='utf-8')

    peer = tmp_path / 'peer_config_routing.lua'
    peer.write_text(
        """
local mp = require 'mp'

local PAYLOAD = [[
local cfg = import_as('config')
local host = import_as('mp')
cfg.use_storage({
    id = 'ext:routep',
    preset = 'script_opts'
})
cfg.register_many({
    { namespace = 'ext.routep', name = 'accent', type = 'color', default = '#FFFFFF' }
})
host.on_message(function (cmd)
    if cmd == 'inspect' then
        host.set_prop('user-data/routep-volume', tostring(cfg.get('mpv.audio.volume')))
        host.set_prop('user-data/routep-accent', tostring(cfg.get('ext.routep.accent')))
    elseif cmd == 'save' then
        cfg.set('mpv.audio.volume', 88)
        cfg.set('ext.routep.accent', '#445566')
        local ok = cfg.save()
        host.set_prop('user-data/routep-saved', ok and 'true' or 'false')
    end
end)
]]

mp.commandv('script-message-to', 'elxosc', 'define_start')
mp.commandv('script-message-to', 'elxosc', 'define', 'routep', PAYLOAD)
mp.commandv('script-message-to', 'elxosc', 'define_end')
""",
        encoding='utf-8',
    )

    with real_host_factory(
        f'--config-dir={config_dir}',
        f'--script={script}',
        f'--scripts-append={peer}',
        '--force-window=yes',
        '--geometry=1280x720',
    ) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        client.command('script-message-to', 'elxosc', 'elxosc-ext-routep', 'inspect')
        wait_for_property(client, process, log, 'user-data/routep-volume', '72')
        wait_for_property(client, process, log, 'user-data/routep-accent', '#112233')

        client.command('script-message-to', 'elxosc', 'elxosc-ext-routep', 'save')
        wait_for_property(client, process, log, 'user-data/routep-saved', 'true')

    mpv_text = mpv_conf.read_text(encoding='utf-8')
    ext_text = ext_conf.read_text(encoding='utf-8')
    elxosc_text = elxosc_conf.read_text(encoding='utf-8')
    host_log = log.read_text(encoding='utf-8', errors='replace')

    assert 'volume=88\n' in mpv_text
    assert '[profile-demo]\nvolume=40\n' in mpv_text
    assert 'hwdec=auto\n' in mpv_text
    assert 'accent=#445566\n' in ext_text
    assert 'volume' not in elxosc_text
    assert 'accent' not in elxosc_text
    assert "ignoring unknown config key 'hwdec'" not in host_log


def test_player_settings_panel_save_and_restart_restore_real_host(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    config_dir = tmp_path / 'config'
    script_opts = config_dir / 'script-opts'
    script_opts.mkdir(parents=True, exist_ok=True)

    elxosc_conf = script_opts / 'elxosc.conf'
    elxosc_conf.write_text('# keep player settings comment\n', encoding='utf-8')

    peer = tmp_path / 'peer_settings_probe.lua'
    peer.write_text(
        """
local mp = require 'mp'

local PAYLOAD = [[
local cfg = import_as('config')
local host = import_as('mp')
cfg.register({
    namespace = 'ext.sprobe',
    name = 'badge_enabled',
    type = 'boolean',
    default = false,
    access = 'public',
    meta = { label = 'Probe Badge', group = 'Settings Probe' }
})
host.on_message(function (cmd)
    if cmd == 'read' then
        host.set_prop('user-data/sprobe-scale', tostring(cfg.get('player.layout.scale')))
        host.set_prop('user-data/sprobe-accent', tostring(cfg.get('player.appearance.seekbar_progress_color')))
        host.set_prop('user-data/sprobe-ext', tostring(cfg.get('ext.sprobe.badge_enabled')))
    elseif cmd == 'modify-and-save' then
        cfg.set('player.layout.scale', 1.75)
        cfg.set('player.appearance.seekbar_progress_color', '#4CAF50')
        cfg.set('ext.sprobe.badge_enabled', true)
        local ok = cfg.save()
        host.set_prop('user-data/sprobe-saved', ok and 'true' or 'false')
    end
end)
]]

mp.commandv('script-message-to', 'elxosc', 'define_start')
mp.commandv('script-message-to', 'elxosc', 'define', 'sprobe', PAYLOAD)
mp.commandv('script-message-to', 'elxosc', 'define_end')
""",
        encoding='utf-8',
    )

    # Session 1: open settings panel, verify wheel binding + category open/close, save changes to elxosc.conf
    with real_host_factory(
        f'--config-dir={config_dir}',
        f'--script={script}',
        f'--scripts-append={peer}',
        '--force-window=yes',
        '--geometry=1280x720',
    ) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'false')
        client.command('script-message', 'elxosc-settings', 'timeline')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'true')

        bindings = client.command('get_property', 'input-bindings')
        assert any(
            b.get('section', '').startswith('elxosc-wheel') and b.get('key') == 'WHEEL_DOWN'
            for b in (bindings or [])
        ), 'expected active elxosc-wheel binding while settings panel is open'

        client.command('script-message', 'elxosc-settings', 'extensions')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'true')

        client.command('script-message-to', 'elxosc', 'elxosc-ext-sprobe', 'modify-and-save')
        wait_for_property(client, process, log, 'user-data/sprobe-saved', 'true')

        client.command('script-message', 'elxosc-settings-close')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'false')

    saved_text = elxosc_conf.read_text(encoding='utf-8')
    assert '# keep player settings comment' in saved_text
    assert 'player.layout.scale=1.75' in saved_text
    assert 'player.appearance.seekbar_progress_color=#4CAF50' in saved_text
    assert 'ext.sprobe.badge_enabled=yes' in saved_text

    # Session 2: cold restart mpv.net against the same config_dir and verify persisted settings restore
    with real_host_factory(
        f'--config-dir={config_dir}',
        f'--script={script}',
        f'--scripts-append={peer}',
        '--force-window=yes',
        '--geometry=1280x720',
    ) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/elxosc-demo-open', 'false')
        wait_for_property(client, process, log, 'user-data/elxosc-settings-open', 'false')
        client.command('script-message-to', 'elxosc', 'elxosc-ext-sprobe', 'read')
        wait_for_property(client, process, log, 'user-data/sprobe-scale', '1.75')
        wait_for_property(client, process, log, 'user-data/sprobe-accent', '#4CAF50')
        wait_for_property(client, process, log, 'user-data/sprobe-ext', 'true')


@pytest.mark.real_host
def test_controls_enhancement_text_input_and_dropdown_real_host(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    peer = tmp_path / 'peer_controls_enhancement.lua'
    peer.write_text(
        "local mp = require 'mp'\n"
        "local code = [[\n"
        "local host = require('mp')\n"
        "local widgets = import_as('widgets')\n"
        "local material = import_as('material')\n"
        "local TextField = material.TextField\n"
        "local Dropdown = material.Dropdown\n"
        "local SegmentedButton = material.SegmentedButton\n"
        "local Collapsible = widgets.Collapsible\n"
        "local Stack = widgets.Stack\n"
        "local Positioned = widgets.Positioned\n"
        "local PanelState = new_state('CEProbePanelState')\n"
        "function PanelState:init_state()\n"
        "    self.text = 'ab'\n"
        "    self.mode = 'alpha'\n"
        "    host.set_prop('user-data/ce-ready', 'true')\n"
        "    host.set_prop('user-data/ce-submitted', '')\n"
        "    host.set_prop('user-data/ce-dropdown', self.mode)\n"
        "end\n"
        "function PanelState:build()\n"
        "    return Stack({\n"
        "        children = {\n"
        "            Positioned({\n"
        "                left = 100,\n"
        "                top = 100,\n"
        "                child = TextField({\n"
        "                    value = self.text,\n"
        "                    width = 200,\n"
        "                    height = 36,\n"
        "                    on_changed = function (v)\n"
        "                        self:set_state(function () self.text = v end)\n"
        "                    end,\n"
        "                    on_submitted = function (v)\n"
        "                        host.set_prop('user-data/ce-submitted', v)\n"
        "                    end\n"
        "                })\n"
        "            }),\n"
        "            Positioned({\n"
        "                left = 100,\n"
        "                top = 180,\n"
        "                child = Dropdown({\n"
        "                    value = self.mode,\n"
        "                    width = 200,\n"
        "                    items = {\n"
        "                        { value = 'alpha', label = 'Alpha' },\n"
        "                        { value = 'beta', label = 'Beta' }\n"
        "                    },\n"
        "                    on_changed = function (v)\n"
        "                        host.set_prop('user-data/ce-dropdown', v)\n"
        "                        self:set_state(function () self.mode = v end)\n"
        "                    end\n"
        "                })\n"
        "            }),\n"
        "            Positioned({\n"
        "                left = 100,\n"
        "                top = 260,\n"
        "                child = Collapsible({\n"
        "                    expanded = true,\n"
        "                    child = SegmentedButton({\n"
        "                        value = self.mode,\n"
        "                        width = 160,\n"
        "                        segments = {\n"
        "                            { value = 'alpha', label = 'Alpha' },\n"
        "                            { value = 'beta', label = 'Beta' }\n"
        "                        },\n"
        "                        on_changed = function (v)\n"
        "                            self:set_state(function () self.mode = v end)\n"
        "                        end\n"
        "                    })\n"
        "                })\n"
        "            })\n"
        "        }\n"
        "    })\n"
        "end\n"
        "local Panel = new_widget('CEProbePanel')\n"
        "function Panel:create_state() return PanelState() end\n"
        "bind('app.extension', Panel())\n"
        "]]\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_start')\n"
        "mp.commandv('script-message-to', 'elxosc', 'define', 'ce-probe', code)\n"
        "mp.commandv('script-message-to', 'elxosc', 'define_end')\n",
        encoding='utf-8',
    )
    media = tmp_path / 'ce_probe.wav'
    with wave.open(str(media), 'wb') as stream:
        stream.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        stream.writeframes(bytes(48000 * 2 * 10))
    with real_host_factory(
        f'--script={script}', f'--scripts-append={peer}', '--force-window=yes',
        '--geometry=1280x720', direct_input=True
    ) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/ce-ready', 'true')
        client.command('set_property', 'pause', True)
        client.command('loadfile', str(media))
        wait_for_property(client, process, log, 'idle-active', False)

        def text_input_active():
            bindings = client.command('get_property', 'input-bindings') or []
            return any(
                b.get('section') == 'elxosc-text-input' and b.get('priority', -1) >= 0
                for b in bindings
            )

        assert not text_input_active(), 'elxosc-text-input must be inactive before focus'
        with DirectInput(process, client) as pointer:
            # Focus TextField at (100..300, 100..136)
            pointer.click(200, 118)
            deadline = time.monotonic() + 5
            while not text_input_active():
                assert time.monotonic() < deadline, log.read_text(errors='replace')
                time.sleep(0.05)
            client.command('keypress', 'END')
            # Exercise physical keydown + keyup pairs to guard against double-fire on release.
            client.command('keydown', 'x')
            time.sleep(0.02)
            client.command('keyup', 'x')
            client.command('keydown', 'y')
            time.sleep(0.02)
            client.command('keyup', 'y')
            client.command('keydown', 'KP7')
            time.sleep(0.02)
            client.command('keyup', 'KP7')
            client.command('keydown', 'BS')
            time.sleep(0.02)
            client.command('keyup', 'BS')
            client.command('keypress', 'ENTER')
            wait_for_property(client, process, log, 'user-data/ce-submitted', 'abxy')
            deadline = time.monotonic() + 5
            while text_input_active():
                assert time.monotonic() < deadline, log.read_text(errors='replace')
                time.sleep(0.05)

            # Open Dropdown at (100..300, 180..208) and click 2nd option ('Beta')
            pointer.click(200, 194)
            time.sleep(0.25)
            pointer.click(200, 260)
            wait_for_property(client, process, log, 'user-data/ce-dropdown', 'beta')
