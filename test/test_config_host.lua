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
local ConfigItem = config_mod.ConfigItem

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
    F.raises(beta_env._post_seal_fn, 'outside the active attempt', 'dynamic register after seal throws')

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

F.section('config host: top_level .conf protection, multi-storage routing, and Define use_storage')

F.test('ConfBackend section_mode=top_level preserves [profile] blocks and bare flags safely', function ()
    local sample = table.concat({
        '# mpv top-level settings',
        'fullscreen',
        'volume=80',
        'osc=no',
        '',
        '[extension.mp4]',
        'volume=50',
        'hwdec=nvdec',
        '',
        '[low-latency]',
        'profile=fast',
        ''
    }, '\n')

    local parsed, diags = conf_mod.parse_conf(sample, { section_mode = 'top_level' })
    F.eq(#diags, 0, 'top_level ignores bare flags without malformed_line warnings')
    F.eq(parsed.volume, '80', 'top-level volume parsed')
    F.eq(parsed.osc, 'no', 'top-level osc parsed')
    F.eq(parsed.hwdec, nil, 'profile hwdec NOT leaked into top-level')
    F.eq(parsed.profile, nil, 'second profile NOT leaked into top-level')

    local volume_item = ConfigItem({ namespace = 'mpv', name = 'volume', type = 'number', default = 100 })
    local hwdec_item = ConfigItem({ namespace = 'mpv', name = 'hwdec', type = 'string', default = 'auto' })
    local updated = conf_mod.update_conf(sample, {
        values = { volume = 65, hwdec = 'auto-safe' },
        formatted = { volume = '65', hwdec = 'auto-safe' },
        dirty_values = { volume = 65, hwdec = 'auto-safe' },
        dirty_formatted = { volume = '65', hwdec = 'auto-safe' },
        removed = { osc = true },
        items = { volume = volume_item, hwdec = hwdec_item }
    }, { section_mode = 'top_level' }
    )

    local expected_prefix = '# mpv top-level settings\nfullscreen\nvolume=65\nhwdec=auto-safe\n\n'
        .. '[extension.mp4]\nvolume=50\nhwdec=nvdec\n'
    F.ok(updated:find(expected_prefix, 1, true) ~= nil, 'new key inserted before [profile] and [profile] untouched')
    F.ok(updated:find('%[low%-latency%]\nprofile=fast\n', 1) ~= nil, 'subsequent profile block untouched')
end)

F.test('MpConfig mount_conf splits persistence across elxosc.conf and mpv.conf', function ()
    reset_fake()
    local base_dir = os.getenv('TEMP') or os.getenv('TMP') or '.'
    local elxosc_path = base_dir .. '/elxosc_split_default_' .. tostring(os.time()) .. '.conf'
    local mpv_path = base_dir .. '/elxosc_split_mpv_' .. tostring(os.time()) .. '.conf'
    os.remove(elxosc_path)
    os.remove(mpv_path)

    local mpv_handle = assert(io.open(mpv_path, 'wb'))
    mpv_handle:write('# user mpv.conf\nvolume=70\n\n[anime]\nvolume=100\n')
    mpv_handle:close()

    local config_host = MpConfig({ conf_path = elxosc_path, script_opts = {} })
    config_host:load_initial()
    config_host:mount_conf({
        id = 'mpv',
        path = mpv_path,
        prefixes = { 'mpv' },
        key_mode = 'relative',
        section_mode = 'top_level',
        ignore_unknown = true
    })
    config_host.registry:register({ key = 'player.scale', type = 'number', default = 1.0 })
    config_host.registry:register({ namespace = 'mpv', name = 'volume', type = 'number', default = 100 })
    config_host:seal()

    F.eq(config_host.store:get('mpv.volume'), 70, 'mpv.conf loaded into mpv.volume')
    config_host.store:set('player.scale', 1.4, { actor = 'user_ui' })
    config_host.store:set('mpv.volume', 85, { actor = 'user_ui' })
    local ok, err = config_host:save()
    F.eq(ok, true, 'multi-file save succeeds: ' .. tostring(err))

    local f1 = assert(io.open(elxosc_path, 'rb'))
    local elxosc_text = f1:read('*a')
    f1:close()
    local f2 = assert(io.open(mpv_path, 'rb'))
    local mpv_text = f2:read('*a')
    f2:close()

    F.ok(elxosc_text:find('player.scale=1.4', 1, true) ~= nil, 'elxosc.conf has player.scale')
    F.eq(elxosc_text:find('volume', 1, true), nil, 'elxosc.conf does not contain mpv.volume')
    F.ok(
        mpv_text:find('volume=85\n\n%[anime%]\nvolume=100\n', 1) ~= nil,
        'mpv.conf updated top-level and preserved [anime]'
    )

    os.remove(elxosc_path)
    os.remove(elxosc_path .. '.tmp')
    os.remove(mpv_path)
    os.remove(mpv_path .. '.tmp')
end)

F.test('Define rollback restores live config and only a published attempt delivers changes', function ()
    reset_fake()
    local backend = MemoryBackend()
    local store = ConfigStore({ backend = backend })
    store.registry:register({ key = 'core.shared', type = 'number', default = 0, access = 'public' })
    store:set('core.shared', 9)
    local probe = { events = 0 }
    local define = MpDefine({ config_store = store, builtins = { probe = probe, error = error } })
    probe.inject_cleanup_failure = function ()
        define._disposers[#define._disposers + 1] = function ()
            probe.cleanup = true
            error('cleanup failed')
        end
    end
    store:on_any(function () error('listener failed after publication') end)
    store:on_any(function (event)
        probe.events = probe.events + 1
        probe.published = define.session.modules:has('ext.retry.result')
        probe.event = event
    end)
    local schema = [[
        local cfg = require('config')
        cfg.register({ key = 'ext.retry.a', type = 'number', default = 1 })
        cfg.register({ key = 'ext.retry.b', type = 'number', default = 2 })
    ]]
    define:register(
        'retry',
        schema
            .. [[
        cfg.batch(function (raw)
            probe.raw = raw ~= nil
            cfg.reset('core.shared')
            cfg.set('core.shared', 7)
            cfg.batch(function () cfg.set('ext.retry.a', 41) end)
            cfg.set_transient('ext.retry.b', 42)
        end)
        probe.a, probe.b, probe.shared = cfg.get('ext.retry.a'), cfg.get('ext.retry.b'), cfg.get('core.shared')
        probe.saved, probe.reason = cfg.save()
        cfg.discard_unsaved()
        cfg.set('ext.retry.a', 41)
        cfg.on_any(function () probe.stale = true end)
        probe.inject_cleanup_failure()
        error('discard the first attempt')
    ]]
    )
    define:register(
        'retry',
        schema
            .. [[
        probe.first, probe.second = cfg.get('ext.retry.a'), cfg.get('ext.retry.b')
        probe.prior = cfg.get('core.shared')
        probe.dirty = cfg.dirty_keys()
        cfg.on_any(function () probe.listener_saved, probe.listener_reason = cfg.save() end)
        cfg.set('core.shared', 11)
        cfg.batch(function () cfg.set('core.shared', 12) end)
        probe.before = probe.events
        mod('result', { value = 12 })
    ]]
    )
    define:register('retry', 'probe.extra = true')
    define:close()
    store:seal({ silent = true })
    F.eq(probe.raw, false, 'batch keeps the store private')
    F.eq(probe.a, 41, 'read own user layer')
    F.eq(probe.b, 42, 'read own transient layer')
    F.eq(probe.shared, 7, 'writes to existing public key')
    F.eq(probe.saved, false, 'save refused')
    F.eq(probe.cleanup, true, 'failed cleanup exercised')
    F.eq(probe.stale, nil, 'remaining subscription released despite cleanup failure')
    F.eq(probe.listener_saved, false, 'listener cannot persist partially initialized configuration')
    F.ok(probe.listener_reason:find('initialization'), 'listener receives phase reason')
    F.ok(probe.reason:find('initialization'), 'save refusal identifies the phase')
    F.eq(backend.save_count, 0, 'no backend writes')
    F.eq(probe.first, 1, 'clean user value on retry')
    F.eq(probe.second, 2, 'clean transient value on retry')
    F.eq(probe.prior, 9, 'existing dirty value restored')
    F.eq(#probe.dirty, 1, 'no leaked dirty keys')
    F.eq(probe.dirty[1], 'core.shared', 'original dirty key')
    F.eq(store:get('ext.retry.a'), 1, 'user default survives seal')
    F.eq(store:get('ext.retry.b'), 2, 'transient default survives seal')
    F.eq(probe.before, 0, 'no listener fires during initialization')
    F.eq(probe.events, 1, 'only successful attempt emits a coalesced change')
    F.ok(probe.published, 'module visible to listener')
    F.eq(probe.event.old_value, 9, 'first previous value')
    F.eq(probe.event.new_value, 12, 'last staged value')
    F.eq(probe.extra, nil, 'throwing listener did not trigger retry')
    F.ok(store:save(), 'explicit runtime save is enabled after notification')
    F.eq(backend.save_count, 1, 'exactly one runtime save')
    define:shutdown()
end)

F.test('preflight rejects invalid routes before publishing modules, subscriptions and translations', function ()
    reset_fake()
    local store = ConfigStore({ backend = MemoryBackend() })
    local probe = { consumers = 0, tries = 0 }
    local define = MpDefine({
        config_store = store,
        builtins = { probe = probe, backend = MemoryBackend(), Text = require('widgets').Text }
    })
    local manifest = '{"provides":{"modules":["api"]}}'
    local invalid = [[
        local cfg = require('config')
        require('mp').on_message(function () end)
        cfg.on_any(function () end)
        require('i18n').register({ locales = { en = { open = 'Stale' } } })
        bind('slot', Text('stale'))
        mod('api', { value = 'stale' })
        probe.tries = probe.tries + 1
    ]]
    local missing = invalid
        .. [[
        cfg.register({ key = 'ext.problem.key', type = 'number', default = 1, storage = 'missing' })
    ]]
    local collision = invalid
        .. [[
        cfg.use_storage({ backend = backend, id = 'temp', key_mode = 'name', prefixes = { 'ext.problem' } })
        cfg.register({ key = 'ext.problem.a.x', type = 'number', default = 1 })
        cfg.register({ key = 'ext.problem.b.x', type = 'number', default = 2 })
    ]]
    define:listen()
    F.ok(
        define:register(
            'consumer',
            [[
        probe.consumers = probe.consumers + 1
        probe.observed = require('ext.recovered.api').value
    ]], '{"requires":["ext.recovered.api"]}'
        ), 'consumer queued first'
    )
    define:register('blocked', 'probe.blocked = true', '{"requires":["ext.broken.api"]}')
    define:register('recovered', missing, manifest)
    define:register('recovered', collision, manifest)
    define:register(
        'recovered',
        [[
        require('mp').on_message(function () probe.delivered = true end)
        require('i18n').register({ locales = { en = { open = 'Live' } } })
        mod('api', { value = 'committed' })
    ]], manifest
    )
    define:register('broken', missing, manifest)
    define:register('free', "bind('slot', Text('independent'))")
    define:close()
    store:seal()
    F.ok(store:is_sealed(), 'unrelated configuration sealed')
    F.eq(probe.tries, 3, 'invalid candidates reached preflight')
    F.eq(probe.consumers, 1, 'required consumer executed once')
    F.eq(probe.observed, 'committed', 'consumer sees successful retry only')
    F.eq(probe.blocked, nil, 'failed provider blocks consumer')
    F.ok(not define.session.modules:has('ext.broken.api'), 'no failed export')
    F.eq(store:get_storage('temp'), nil, 'colliding mount rolled back')
    F.eq(store:has('ext.problem.key'), false, 'missing storage item rolled back')
    F.eq(store:subscription_count(), 0, 'staged subscriptions released')
    F.eq(#define.translations, 1, 'only one language delegate survives')
    F.eq(#define.session:contribution_snapshot(), 1, 'only the independent binding survives')
    F.eq(fake.log['elxosc-ext-broken'], nil, 'failed receiver removed')
    F.eq(#fake.commands, 5, 'one terminal notification per scope')
    fake.log['elxosc-ext-recovered']()
    F.ok(probe.delivered, 'successful retry owns the receiver')
    fake.log.define_status('blocked')
    F.eq(fake.commands[6][5], 'failed', 'late query returns failure')
    F.eq(fake.commands[6][6], '', 'failed address withheld')
    F.eq(fake.commands[6][7], 'blocked by broken: initialization failed', 'late query retains chain')
    define:shutdown()
end)

F.test('Define config.use_storage supports preset, path, custom backend, and payload rollback', function ()
    reset_fake()
    local base_dir = os.getenv('TEMP') or os.getenv('TMP') or '.'
    local default_path = base_dir .. '/elxosc_def_default_' .. tostring(os.time()) .. '.conf'
    local ext_path = base_dir .. '/elxosc_def_ext_' .. tostring(os.time()) .. '.conf'
    os.remove(default_path)
    os.remove(ext_path)

    local ext_seed = assert(io.open(ext_path, 'wb'))
    ext_seed:write('accent=#112233\n')
    ext_seed:close()

    local config_host = MpConfig({ conf_path = default_path, script_opts = {} })
    config_host:load_initial()
    local define = MpDefine({ config = config_host })
    define.session:define_start()

    -- Failing payload mounts a storage then throws -> must roll back both storage and items!
    define.session:define(
        'broken_ext',
        [[
        local cfg = import_as('config')
        cfg.use_storage({
            backend = {
                load = function() return { k = '9' }, {} end,
                save = function() return true, nil end
            }
        })
        cfg.register({ namespace = 'ext.broken_ext', name = 'k', type = 'number', default = 0 })
        error('boom after use_storage')
    ]]
    )
    F.eq(config_host.store:get_storage('ext:broken_ext'), nil, 'rolled back use_storage mount')
    F.eq(config_host.store:has('ext.broken_ext.k'), false, 'rolled back item registration')

    -- Path storage payload
    local path_code = string.format(
        [[
        local cfg = import_as('config')
        local mount = cfg.use_storage({ path = %q })
        _mount_id = mount.id
        cfg.register({ namespace = 'ext.path_ext', name = 'accent', type = 'color', default = '#FFFFFF' })
        _save_fn = function()
            cfg.set('ext.path_ext.accent', '#445566')
            return cfg.save({ storage = mount.id })
        end
    ]], ext_path
    )
    local path_ok = define.session:define('path_ext', path_code)
    F.ok(path_ok ~= nil and define.session:env_for('path_ext') ~= nil, 'path_ext payload committed')

    -- Custom backend payload
    define.session:define(
        'custom_ext',
        [[
        local cfg = import_as('config')
        _saved = {}
        cfg.use_storage({
            backend = {
                load = function() return { enabled = 'yes' }, {} end,
                save = function(_, payload)
                    for k, v in pairs(payload.dirty_formatted) do
                        _saved[k] = v
                    end
                    return true, nil
                end
            }
        })
        cfg.register({ namespace = 'ext.custom_ext', name = 'enabled', type = 'boolean', default = false })
        _post_seal_storage = function()
            cfg.use_storage({ preset = 'script_opts' })
        end
    ]]
    )
    F.ok(define.session:env_for('custom_ext') ~= nil, 'custom_ext payload committed')

    -- Preset script_opts payload
    define.session:define(
        'preset_ext',
        [[
        local cfg = import_as('config')
        local mount = cfg.use_storage({ preset = 'script_opts' })
        _preset_path = mount.backend.path
        cfg.register({ namespace = 'ext.preset_ext', name = 'mode', type = 'string', default = 'auto' })
    ]]
    )
    F.ok(define.session:env_for('preset_ext') ~= nil, 'preset_ext payload committed')
    define.session:define_end()

    config_host:seal()

    F.eq(config_host.store:get('ext.path_ext.accent'), '#112233', 'path_ext loaded from dedicated file')
    F.eq(config_host.store:get('ext.custom_ext.enabled'), true, 'custom_ext loaded from custom backend')
    local preset_env = define.session:env_for('preset_ext')
    F.ok(
        tostring(preset_env._preset_path):find('script-opts/preset_ext.conf', 1, true) ~= nil,
        'preset=script_opts resolves script-opts/<scope_id>.conf'
    )

    local path_env = define.session:env_for('path_ext')
    local save_ok, save_err = path_env._save_fn()
    F.eq(save_ok, true, 'extension targeted save succeeds: ' .. tostring(save_err))
    local verify = assert(io.open(ext_path, 'rb'))
    local ext_content = verify:read('*a')
    verify:close()
    F.ok(ext_content:find('accent=#445566', 1, true) ~= nil, 'extension dedicated file updated')

    local custom_env = define.session:env_for('custom_ext')
    F.raises(custom_env._post_seal_storage, 'outside the active attempt', 'use_storage after seal throws')

    define:shutdown()
    os.remove(default_path)
    os.remove(default_path .. '.tmp')
    os.remove(ext_path)
    os.remove(ext_path .. '.tmp')
end)

F.test('PlayerHostApp hot-updates timeline_async_seek and wires elxosc-settings script messages', function ()
    reset_fake()
    local mp = require 'mp'
    local prev_async = mp.command_native_async
    rawset(mp, 'command_native_async', function (_, done)
        if type(done) == 'function' then
            done(true, {}, nil)
        end
        return {}
    end)
    local mpv_player_app = require 'host.mpv_player_app'
    local player_config_schema = require 'player.src.config_schema'
    local widgets_mod = require 'widgets'

    local store = ConfigStore({ backend = MemoryBackend() })
    player_config_schema.register_defaults(store.registry)
    store:apply_raw('script_opts', { ['elxosc-timeline-async-seek'] = 'no' }, { silent = true })
    store:seal({ silent = true })

    local app = mpv_player_app.PlayerHostApp(widgets_mod.SizedBox.shrink(), {
        config_store = store
    })
    F.eq(app.actions:has('seek_to_async'), false, 'initial async seek disabled via elxosc-timeline-async-seek=no')
    F.eq(app.actions:has('open_settings'), true, 'open_settings action wired when config_store present')
    F.eq(fake.props['user-data/elxosc-settings-open'], 'false', 'settings-open property initialized false')

    store:set('player.timeline.async_seek', true, { actor = 'user_ui', source = 'user_ui' })
    F.eq(app.actions:has('seek_to_async'), true, 'timeline_async_seek hot-updated actions live')

    local msg = fake.log['elxosc-settings']
    F.ok(type(msg) == 'function', 'elxosc-settings script message registered')
    msg('appearance')
    F.eq(app.settings_controller:is_open(), true, 'elxosc-settings opens panel')
    F.eq(app.settings_controller.active_category, 'appearance', 'elxosc-settings selects category')
    F.eq(fake.props['user-data/elxosc-settings-open'], 'true', 'settings-open property updated true')

    msg('close')
    F.eq(app.settings_controller:is_open(), false, 'elxosc-settings close closes panel')
    F.eq(fake.props['user-data/elxosc-settings-open'], 'false', 'settings-open property updated false')

    app:shutdown()
    rawset(mp, 'command_native_async', prev_async)
    F.eq(fake.log['elxosc-settings'], nil, 'shutdown unregisters elxosc-settings script message')
    F.eq(store:subscription_count(), 0, 'shutdown disposes PlayerHostApp config subscriptions')
end)
