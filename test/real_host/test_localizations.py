"""Installable translations, Define contributions and persistent language choice."""

import json
from pathlib import Path

import pytest

from test_elxosc import wait_for_property


PEER = """
local mp = require 'mp'
local code = [[
local cfg = import_as('config')
local host = import_as('mp')
local i18n = import_as('i18n')
local player = import_as('player')
local widgets = import_as('widgets')
i18n.register({ locales = {
    en = { open = 'Open', close = 'Close' },
    fr = { open = 'Ouvrir', close = 'Fermer' }
} })
local report = i18n.inspect('fr')
host.set_prop('user-data/coverage', tostring(report.file_exists) .. ':' .. table.concat(report.covered, ','))
local accepted = {}
for _, tag in ipairs({'es', 'it', 'de', 'pt', 'ja', 'ru', 'ko', 'fr-CA'}) do
    local status = i18n.inspect(tag)
    if status.file_exists then
        accepted[#accepted + 1] = tag .. ':' .. tostring(status.exists)
    end
end
host.set_prop('user-data/accepted', table.concat(accepted, ','))
host.on_message(function (cmd)
    if cmd == 'save' then
        host.set_prop('user-data/saved', tostring(cfg.save()))
    elseif cmd == 'discard' then
        cfg.discard_unsaved()
    else
        cfg.set('core.locale', cmd)
    end
end)
local State = new_state('LanguageProbeState')
local initial_state
function State:build(context)
    initial_state = initial_state or self
    host.set_prop('user-data/state-retained', tostring(initial_state == self))
    local labels = player.PlayerLocalizations.of(context)
    local tr = i18n.translator(context)
    if tr('open') ~= i18n.translate(context, 'open') or
        player.PlayerLocalizations.translator(context)('settings.title') ~= labels.settings_title then
        error('bound and single-message translations disagree')
    end
    local txt = { cfg.get('core.locale'), labels.settings_tooltip, labels.settings_title,
        tr('open'), tr('close', nil, '-') }
    host.set_prop('user-data/labels', table.concat(txt, ':'))
    return widgets.SizedBox({ width = 1, height = 1 })
end
local Probe = new_widget('LanguageProbe')
function Probe:create_state() return State() end
bind('app.extension', Probe())
]]
mp.commandv('script-message-to', 'elxosc', 'define_start')
mp.commandv('script-message-to', 'elxosc', 'define', 'demo', code)
mp.commandv('script-message-to', 'elxosc', 'define_end')
"""


@pytest.mark.real_host
def test_language_pack_lifecycle(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / 'main.lua'
    config = tmp_path / 'config'
    root = config / 'elxosc-locales'
    root.mkdir(parents=True)
    opts = config / 'script-opts' / 'elxosc.conf'
    opts.parent.mkdir()
    opts.write_text('core.locale=en\n', encoding='utf-8')
    peer = tmp_path / 'peer_languages.lua'
    peer.write_text(PEER.replace(", close = 'Close'", '').replace(", close = 'Fermer'", ''), encoding='utf-8')
    fr = root / 'fr.json'
    for example in ('fr.json', 'zh-Hans.json'):
        (root / example).write_bytes((script.parent / 'locales' / example).read_bytes())
    (root / 'es.json').write_bytes(b'{')
    for tag, data in {
        'it': {'messages': {'extension.demo': {}}},
        'de': {'messages': {'extension.demo': [], 'player': {'controls.settings': 'Optionen',
                                                           'settings.title': '{bad}'}}},
        'pt': {'version': 2},
        'ja': {'locale': 'en'},
        'ru': {'messages': {'player': ['invalid']}},
        'ko': {},
    }.items():
        pack = dict(version=1, locale=tag, name=tag, messages={'player': {'settings.title': 'test'}})
        pack.update(data)
        raw = json.dumps(pack).encode()
        if tag == 'ko':
            raw = raw.replace(b'test', b'\xff')
        (root / f'{tag}.json').write_bytes(raw)
    for tag in ('fr_CA', 'fr-CA'):
        (root / f'{tag}.json').write_text(fr.read_text('utf-8').replace('"fr"', '"fr-CA"')
                                         .replace('Paramètres', 'conflict'), encoding='utf-8')
    before = {path.name: path.read_bytes() for path in root.iterdir()}
    args = (f'--config-dir={config}', f'--script={script}', f'--scripts-append={peer}', '--force-window=yes')
    with real_host_factory(*args) as (client, _, process, log):
        def check(expected):
            wait_for_property(client, process, log, 'user-data/labels', expected)

        def send(cmd):
            client.command('script-message-to', 'elxosc', 'elxosc-ext-demo', cmd)

        check('en:Settings:Settings:Open:-')
        wait_for_property(client, process, log, 'user-data/accepted', 'it:true,de:false')
        wait_for_property(client, process, log, 'user-data/coverage', 'true:open')
        send('zh_Hans')
        check('zh-Hans:偏好设置:设置:Open:-')
        send('discard')
        check('en:Settings:Settings:Open:-')
        send('de')
        check('de:Optionen:Settings:Open:-')
        send('fr_CA')
        check('fr-CA:Paramètres:Settings:Ouvrir la démo:-')
        send('fr')
        check('fr:Paramètres:Settings:Ouvrir la démo:-')
        assert client.command('get_property', 'user-data/state-retained') == 'true'
        send('save')
        wait_for_property(client, process, log, 'user-data/saved', 'true')

    assert 'core.locale=fr' in opts.read_text('utf-8')
    assert fr.read_bytes() == before['fr.json']
    peer.write_text(PEER, encoding='utf-8')
    fr.unlink()
    with real_host_factory(*args) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/coverage', 'false:')
        wait_for_property(client, process, log, 'user-data/labels', 'fr:Settings:Settings:Ouvrir:Fermer')
    assert not fr.exists()
    fr.write_bytes(before['fr.json'])
    with real_host_factory(*args) as (client, _, process, log):
        wait_for_property(client, process, log, 'user-data/labels', 'fr:Paramètres:Settings:Ouvrir la démo:Fermer')
    assert {path.name: path.read_bytes() for path in root.iterdir()} == before
