-- Host .conf persistence backend, script-opts filtering, two-phase sealing,
-- and Define scoped config facade (with mp stubbed out).
---@namespace test.config_host
---@using elxosc
---@using elxosc.config
---@using elxosc.host

---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require 'framework'
local mp_stub = require 'mp_stub'
mp_stub.install()

local fake = mp_stub.fake
local reset_fake = mp_stub.reset

local conf_mod = require 'host.mpv_config_conf'
local mpv_config = require 'host.mpv_config'
local mpv_define = require 'host.mpv_define'
local config_mod = require 'config'

local ConfBackend = conf_mod.ConfBackend
local MpConfig = mpv_config.MpConfig
local MpDefine = mpv_define.MpDefine
local MemoryBackend = config_mod.MemoryBackend
local ConfigStore = config_mod.ConfigStore

F.section('config host: .conf parser and comment-preserving writer')

F.test('parse_conf handles comments, blank lines, quotes, color # values and malformed lines', function ()
    local content = table.concat({
        '# Top comment',
        '',
        'player.accent = #2196F3',
        'player.title = "  Hello \\"World\\"  "',
        'elxosc-timeline-async-seek=no',
        'broken_line_without_equals',
        '  # indented comment',
        'ext.demo.flag=yes'
    }, '\n')

    local raw_map, diags = conf_mod.parse_conf(content)
    F.eq(raw_map['player.accent'], '#2196F3', 'hash inside color value preserved')
    F.eq(raw_map['player.title'], '  Hello "World"  ', 'quoted spaces and escapes unescaped')
    F.eq(raw_map['elxosc-timeline-async-seek'], 'no', 'alias line parsed')
    F.eq(raw_map['ext.demo.flag'], 'yes', 'extension key parsed')
    F.eq(#diags, 1, 'one malformed line warning')
    F.eq(diags[1].code, 'malformed_line', 'malformed_line diagnostic')
    F.eq(diags[1].line, 6, 'line number recorded')
end)

F.test('update_conf preserves comments, blank lines, unknown keys, alias spellings and order', function ()
    local original = table.concat({
        '# User preferences',
        '',
        '  elxosc-timeline-async-seek=yes',
        'unknown.preserved=keepme',
        'player.accent=#112233',
        'player.removed=old'
    }, '\n')
        .. '\n'

    local store = ConfigStore()
    local item_seek = store.registry:register({
        key = 'core.async_seek',
        type = 'boolean',
        default = true,
        alias = 'elxosc-timeline-async-seek'
    })
    local item_accent = store.registry:register({
        key = 'player.accent',
        type = 'color',
        default = '#FFFFFF'
    })
    local item_removed = store.registry:register({
        key = 'player.removed',
        type = 'string',
        default = 'def'
    })
    local item_added = store.registry:register({
        key = 'player.added',
        type = 'string',
        default = '  spaced  '
    })

    local updated = conf_mod.update_conf(original, {
        values = {},
        formatted = {},
        dirty_values = {},
        dirty_formatted = {
            ['core.async_seek'] = 'no',
            ['player.added'] = '  spaced  '
        },
        removed = {
            ['player.removed'] = true
        },
        items = {
            ['core.async_seek'] = item_seek,
            ['player.accent'] = item_accent,
            ['player.removed'] = item_removed,
            ['player.added'] = item_added
        }
    })

    local expected = table.concat({
        '# User preferences',
        '',
        '  elxosc-timeline-async-seek=no',
        'unknown.preserved=keepme',
        'player.accent=#112233',
        'player.added="  spaced  "'
    }, '\n')
        .. '\n'
    F.eq(updated, expected, 'in-place update preserves comments, order, alias, unknown and quotes')
end)

F.test('ConfBackend performs sandbox file round-trip and handles missing file cleanly', function ()
    local tmp_path = 'tmp/test_elxosc_config_roundtrip.conf'
    os.remove(tmp_path)
    os.remove(tmp_path .. '.tmp')

    local backend = ConfBackend({ path = tmp_path })
    local missing_map, missing_diags = backend:load()
    F.eq(next(missing_map), nil, 'missing .conf yields empty map')
    F.eq(#missing_diags, 0, 'missing .conf yields no error diagnostics')

    local handle = assert(io.open(tmp_path, 'wb'))
    handle:write('# kept header\nplayer.scale=1.25\n')
    handle:close()

    local store = ConfigStore({ backend = backend })
    store.registry:register({ key = 'player.scale', type = 'number', default = 1.0 })
    store.registry:register({ key = 'player.accent', type = 'color', default = '#2196F3' })
    store:load_backend({ silent = true })
    F.eq(store:get('player.scale'), 1.25, 'loaded from disk .conf')

    store:set('player.scale', 1.5, { actor = 'user_ui', source = 'user_ui' })
    store:set('player.accent', '#00AAFF', { actor = 'user_ui', source = 'user_ui' })
    local ok, err = store:save()
    F.eq(ok, true, 'disk save succeeds: ' .. tostring(err))

    local verify_handle = assert(io.open(tmp_path, 'rb'))
    local on_disk = verify_handle:read('*a')
    verify_handle:close()
    F.ok(on_disk:find('# kept header', 1, true) ~= nil, 'header comment preserved on disk')
    F.ok(on_disk:find('player.scale=1.5', 1, true) ~= nil, 'updated scale on disk')
    F.ok(on_disk:find('player.accent=#00AAFF', 1, true) ~= nil, 'new color appended on disk')

    os.remove(tmp_path)
    os.remove(tmp_path .. '.tmp')
end)

F.section('config host: MpConfig two-phase lifecycle and Define config facade')

F.test('extract_script_opts filters out unrelated mpv scripts while keeping elxosc prefixes and aliases', function ()
    reset_fake()
    local config_host = MpConfig({
        backend = MemoryBackend({
            initial = {
                ['ext.alpha.count'] = '7',
                ['bogus.in.conf'] = 'x'
            }
        }),
        script_opts = {
            ['osc-layout'] = 'bottombar',
            ['stats-font_size'] = '24',
            ['elxosc-timeline-async-seek'] = 'no',
            ['elxosc.ext.alpha.enabled'] = 'no',
            ['elxosc-unknown-flag'] = '1'
        }
    })
    config_host.registry:register({
        key = 'core.async_seek',
        type = 'boolean',
        default = true,
        alias = 'elxosc-timeline-async-seek'
    })
    config_host:load_initial()
    F.eq(config_host.store:get('core.async_seek'), false, 'script-opts alias applied in phase 1')

    local define = MpDefine({ config = config_host })
    define.session:define_start()

    -- Failed payload rolls back both schema registrations and config subscriptions.
    define.session:define(
        'broken',
        [[
        local cfg = import_as('config')
        cfg.register({ key = 'ext.broken.temp', type = 'boolean', default = true })
        cfg.on_any(function () end)
        error('payload boom')
    ]]
    )
    F.eq(config_host.registry:has('ext.broken.temp'), false, 'failed payload rolled back config schema')
    F.eq(config_host.store:subscription_count(), 0, 'failed payload rolled back config subscription')

    local events = {}
    define.session:define(
        'alpha',
        [[
        local cfg = import_as('config')
        cfg.register_many({
            { key = 'ext.alpha.count', type = 'number', integer = true, default = 1, access = 'owner' },
            { key = 'ext.alpha.enabled', type = 'boolean', default = true, access = 'public' }
        })
        cfg.on_prefix('ext.alpha', function (ev)
            _last_key = ev.key
            _last_val = ev.new_value
        end)
    ]]
    )
    define.session:define(
        'beta',
        [[
        local cfg = import_as('config')
        _set_owner_ok, _set_owner_err = cfg.set('ext.alpha.count', 99)
        _set_pub_ok = cfg.set('ext.alpha.enabled', true)
        _post_seal_fn = function ()
            cfg.register({ key = 'ext.beta.late', type = 'boolean', default = false })
        end
    ]]
    )
    define.session:define_end()

    local seal_diags = config_host:seal()
    F.eq(config_host.store:is_sealed(), true, 'store sealed')
    F.eq(config_host.store:get('ext.alpha.count'), 7, 'pending .conf applied to ext.alpha.count')
    F.eq(config_host.store:get('ext.alpha.enabled'), true, 'beta public write won over script_opts')
    F.eq(config_host.store:get_layer('ext.alpha.enabled', 'script_opts'), false, 'script_opts recorded underneath')

    local beta_env = define.session:env_for('beta')
    F.eq(beta_env._set_owner_ok, false, 'beta denied writing alpha owner key')
    F.ok(tostring(beta_env._set_owner_err):find('restricted to owner', 1, true) ~= nil, 'owner error message')
    F.eq(beta_env._set_pub_ok, true, 'beta allowed writing alpha public key')
    F.raises(beta_env._post_seal_fn, 'sealed', 'dynamic register after seal throws')

    local alpha_env = define.session:env_for('alpha')
    config_host.store:set('ext.alpha.count', 12, { actor = 'user_ui', source = 'user_ui' })
    F.eq(alpha_env._last_key, 'ext.alpha.count', 'alpha subscription received change')
    F.eq(alpha_env._last_val, 12, 'alpha subscription received new value')

    -- Only bogus.in.conf and elxosc-unknown-flag should warn; osc-layout and stats-font_size ignored!
    local unknown_keys = {}
    for _, diag in ipairs(seal_diags) do
        if diag.code == 'unknown_key' then
            unknown_keys[diag.key] = true
        end
    end
    F.eq(unknown_keys['bogus.in.conf'], true, 'unknown .conf key warned')
    F.eq(unknown_keys['elxosc-unknown-flag'], true, 'unknown elxosc- script-opt warned')
    F.eq(unknown_keys['osc-layout'], nil, 'other script option silently ignored')
    F.eq(unknown_keys['stats-font_size'], nil, 'other script option silently ignored')

    define:shutdown()
    F.eq(config_host.store:subscription_count(), 0, 'MpDefine:shutdown disposed extension config subscriptions')
end)
