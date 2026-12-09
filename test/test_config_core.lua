-- Configuration data and management layers (zero mp, zero UI dependency).
---@namespace test.config_core
---@using elxosc
---@using elxosc.config

---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require 'framework'
local config = require 'config'
local schema_mod = require 'config.src.schema'
local backend_mod = require 'config.src.backend'
local registry_mod = require 'config.src.registry'
local store_mod = require 'config.src.store'
local catalog = require 'config.package_catalog'

local ConfigItem = schema_mod.ConfigItem
local ConfigBackend = backend_mod.ConfigBackend
local MemoryBackend = backend_mod.MemoryBackend
local ConfigRegistry = registry_mod.ConfigRegistry
local ConfigStore = store_mod.ConfigStore

F.section('config: module identity and zero-mp boundary')

F.test('collector, direct sources, slash aliases and catalog share class identity', function ()
    F.eq(config.ConfigItem, ConfigItem, 'ConfigItem collector identity')
    F.eq(config.ConfigBackend, ConfigBackend, 'ConfigBackend collector identity')
    F.eq(config.MemoryBackend, MemoryBackend, 'MemoryBackend collector identity')
    F.eq(config.ConfigRegistry, ConfigRegistry, 'ConfigRegistry collector identity')
    F.eq(config.ConfigStore, ConfigStore, 'ConfigStore collector identity')
    ---@diagnostic disable-next-line: unresolved-require
    F.eq(require('config/src/store.lua'), store_mod, 'slash alias shares module table')
    local packages = {}
    for _, pkg in ipairs(catalog.collect()) do
        packages[pkg.name] = pkg.exports
    end
    F.eq(packages['config'].ConfigStore, ConfigStore, 'catalog config root class identity')
    F.eq(packages['config.schema'].ConfigItem, ConfigItem, 'catalog config.schema class identity')
    F.eq(packages['config.backend'].MemoryBackend, MemoryBackend, 'catalog config.backend class identity')
    F.eq(packages['config.registry'].ConfigRegistry, ConfigRegistry, 'catalog config.registry class identity')
    F.eq(packages['config.store'].ConfigStore, ConfigStore, 'catalog config.store class identity')
end)

F.section('config: schema validation, normalization, meta and access guard')

F.test('all 5 scalar types validate, coerce strings and normalize deterministically', function ()
    local flag = ConfigItem({ key = 'core.demo.enabled', type = 'boolean', default = true })
    local ok, val = flag:validate('no', true)
    F.eq(ok, true, 'boolean yes/no string')
    F.eq(val, false, 'boolean no -> false')
    ok, val = flag:validate('TRUE', true)
    F.eq(ok, true, 'boolean uppercase TRUE')
    F.eq(val, true, 'boolean TRUE -> true')
    ok = flag:validate('maybe', true)
    F.eq(ok, false, 'invalid boolean rejected')
    F.eq(flag:format_value(true), 'yes', 'format boolean true')
    F.eq(flag:format_value(false), 'no', 'format boolean false')

    local delay = ConfigItem({
        key = 'player.auto_hide.delay',
        type = 'number',
        default = 2.0,
        min = 0,
        max = 10,
        step = 0.5
    })
    ok, val = delay:validate('3.5', true)
    F.eq(ok, true, 'number string coerced')
    F.eq(val, 3.5, 'number string value')
    F.eq((delay:validate(0 / 0, false)), false, 'NaN rejected')
    F.eq((delay:validate(math.huge, false)), false, 'Inf rejected')
    F.eq((delay:validate(-0.1, false)), false, 'below min rejected')
    F.eq((delay:validate(10.5, false)), false, 'above max rejected')

    local count = ConfigItem({
        key = 'player.list.limit',
        type = 'number',
        integer = true,
        default = 20,
        min = 1
    })
    F.eq((count:validate(5, false)), true, 'integer accepted')
    F.eq((count:validate(5.5, false)), false, 'non-integer rejected')

    local title = ConfigItem({
        key = 'ext.my-plugin.label',
        type = 'string',
        default = 'hello',
        allow_empty = false,
        max_length = 8,
        pattern = '^[%w_%-]+$'
    })
    F.eq((title:validate('ok_1', false)), true, 'valid string')
    F.eq((title:validate('', false)), false, 'empty rejected when allow_empty=false')
    F.eq((title:validate('too_long_string', false)), false, 'max_length enforced')
    F.eq((title:validate('bad space', false)), false, 'pattern enforced')

    local mode = ConfigItem({
        key = 'player.top_bar.mode',
        type = 'enum',
        choices = { 'auto', 'always', 'never' },
        default = 'auto'
    })
    ok, val = mode:validate(' always ', true)
    F.eq(ok, true, 'enum trimmed string')
    F.eq(val, 'always', 'enum value')
    F.eq((mode:validate('unknown', false)), false, 'invalid enum rejected')

    local accent = ConfigItem({
        key = 'player.theme.accent',
        type = 'color',
        default = '#2196f3'
    })
    F.eq(accent.default, '#2196F3', 'color normalized uppercase')
    ok, val = accent:validate('#0f8', true)
    F.eq(ok, true, '3-digit hex accepted')
    F.eq(val, '#00FF88', '3-digit hex expanded')
    ok, val = accent:validate('#112233FF', true)
    F.eq(ok, true, 'opaque 8-digit hex accepted')
    F.eq(val, '#112233', 'opaque alpha collapsed to 6-digit canonical')
    ok, val = accent:validate('#11223380', true)
    F.eq(ok, true, 'translucent 8-digit hex accepted')
    F.eq(val, '#11223380', 'translucent alpha preserved')
    ok, val = accent:validate({ r = 1, g = 0, b = 0.5, a = 1 }, false)
    F.eq(ok, true, 'RGBA table normalized')
    F.eq(val, '#FF0080', 'RGBA table hex output')
    F.eq((accent:validate('#GGGGGG', true)), false, 'invalid hex rejected')
end)

F.test('invalid keys, unsupported table type, caller mutation isolation and meta copying', function ()
    F.raises(function ()
        ConfigItem({ key = 'Bad.Upper', type = 'boolean', default = false })
    end, 'invalid config key', 'uppercase key rejected')
    F.raises(function ()
        ConfigItem({ key = 'a..b', type = 'boolean', default = false })
    end, 'invalid config key', 'empty segment rejected')
    F.raises(function ()
        ConfigItem({ key = 'a.table_val', type = 'table', default = {} })
    end, 'unsupported config type', 'nested table schema type rejected')

    local caller_choices = { 'a', 'b' }
    local caller_meta = { label = 'Mode', group = 'General', nested = { order = 1 } }
    local item = ConfigItem({
        key = 'core.mode',
        type = 'enum',
        choices = caller_choices,
        default = 'a',
        meta = caller_meta
    })
    caller_choices[1] = 'mutated'
    caller_meta.label = 'Mutated'
    caller_meta.nested.order = 99
    F.eq(item:get_choices()[1], 'a', 'choices isolated from caller')
    local meta_copy = item:get_meta()
    F.eq(meta_copy.label, 'Mode', 'meta isolated from caller')
    F.eq(meta_copy.nested.order, 1, 'nested meta isolated from caller')
    meta_copy.label = 'LocalEdit'
    F.eq(item:get_meta().label, 'Mode', 'get_meta returns fresh copy')

    local cyclic = {}
    cyclic.self = cyclic
    F.raises(function ()
        ConfigItem({ key = 'core.cyclic', type = 'boolean', default = true, meta = cyclic })
    end, 'cycles', 'cyclic meta rejected')
end)

F.test('access policy guard enforces public, owner and readonly per item', function ()
    local pub = ConfigItem({ key = 'ext.a.pub', type = 'boolean', default = true, owner = 'ext:a', access = 'public' })
    local own = ConfigItem({ key = 'ext.a.own', type = 'boolean', default = true, owner = 'ext:a', access = 'owner' })
    local ro = ConfigItem({ key = 'core.ro', type = 'boolean', default = true, owner = 'core', access = 'readonly' })

    F.eq((schema_mod.can_write(pub, 'ext:b', 'user')), true, 'public writable by other ext')
    F.eq((schema_mod.can_write(own, 'ext:a', 'user')), true, 'owner writable by self')
    F.eq((schema_mod.can_write(own, 'user_ui', 'user')), true, 'owner writable by user_ui')
    F.eq((schema_mod.can_write(own, 'ext:b', 'user')), false, 'owner denied to other ext')
    F.eq((schema_mod.can_write(ro, 'host', 'file')), true, 'readonly writable in file init layer')
    F.eq((schema_mod.can_write(ro, 'host', 'script_opts')), true, 'readonly writable in script_opts init layer')
    F.eq((schema_mod.can_write(ro, 'user_ui', 'user')), false, 'readonly denied in user layer')
    F.eq((schema_mod.can_write(ro, 'core', 'transient')), false, 'readonly denied in transient layer')
end)

F.section('config: registry two-phase ingestion, rollback and sealing')

F.test('two-phase raw ingestion resolves extension keys at seal and warns on remaining unknowns', function ()
    local registry = ConfigRegistry()
    registry:register({
        key = 'core.async_seek',
        type = 'boolean',
        default = true,
        alias = 'elxosc-timeline-async-seek'
    })

    local matched_file, file_diags = registry:ingest_raw('file', {
        ['elxosc-timeline-async-seek'] = 'no',
        ['ext.demo.count'] = '42',
        ['totally.unknown'] = '123'
    })
    F.eq(matched_file['core.async_seek'], false, 'known alias resolved in phase 1')
    F.eq(#file_diags, 0, 'no early warning for pending extension keys')
    F.eq(registry:pending_count(), 2, 'two raw keys held pending')

    local mark = registry:begin_transaction()
    registry:register({ key = 'ext.broken.flag', type = 'boolean', default = false }, { owner = 'ext:broken' })
    F.eq(registry:has('ext.broken.flag'), true, 'registered inside transaction')
    registry:rollback_transaction(mark)
    F.eq(registry:has('ext.broken.flag'), false, 'rolled back cleanly')

    registry:register({ key = 'ext.demo.count', type = 'number', integer = true, default = 1 }, { owner = 'ext:demo' })

    local resolved, seal_diags = registry:seal()
    F.eq(registry:is_sealed(), true, 'registry sealed')
    F.eq(resolved.file['ext.demo.count'], 42, 'extension key resolved on seal')
    F.eq(#seal_diags, 1, 'remaining unknown produces one warning')
    F.eq(seal_diags[1].code, 'unknown_key', 'unknown_key diagnostic code')
    F.eq(seal_diags[1].key, 'totally.unknown', 'unknown key reported')

    F.raises(function ()
        registry:register({ key = 'ext.late.key', type = 'boolean', default = true })
    end, 'sealed', 'dynamic registration after seal forbidden')
end)

F.test('canonical key takes precedence over alias and register_many is atomic', function ()
    local registry = ConfigRegistry()
    registry:register({ key = 'core.flag', type = 'boolean', default = false, alias = 'legacy-flag' })
    local matched, diags = registry:ingest_raw('script_opts', {
        ['core.flag'] = 'yes',
        ['legacy-flag'] = 'no'
    })
    F.eq(matched['core.flag'], true, 'canonical wins over alias')
    F.eq(#diags, 1, 'shadow warning emitted')
    F.eq(diags[1].code, 'alias_shadowed', 'alias_shadowed code')

    F.raises(function ()
        registry:register_many({
            { key = 'ext.batch.first', type = 'boolean', default = true },
            { key = 'core.flag', type = 'boolean', default = false }
        })
    end, 'duplicate config key', 'register_many fails on conflict')
    F.eq(registry:has('ext.batch.first'), false, 'register_many leaves no partial registrations')
end)

F.section('config: store layering, reset, transient, dirty/save, batch and listeners')

F.test('5-layer precedence, transient isolation, reset and save/discard round-trip', function ()
    local backend = MemoryBackend({
        initial = {
            ['player.scale'] = '1.25',
            ['ext.demo.theme'] = 'dark',
            ['ghost.key'] = 'ignored'
        }
    })
    local diagnostics = {}
    local store = ConfigStore({
        backend = backend,
        on_diagnostic = function (diag)
            diagnostics[#diagnostics + 1] = diag
        end
    })
    store.registry:register({ key = 'player.scale', type = 'number', default = 1.0, min = 0.5, max = 3.0 })
    store.registry:register({ key = 'core.readonly_flag', type = 'boolean', default = true, access = 'readonly' })

    local loaded_ok = store:load_backend({ silent = true })
    F.eq(loaded_ok, true, 'backend loaded')
    F.eq(store:get('player.scale'), 1.25, 'file layer overrides default')
    F.eq(store:effective_layer('player.scale'), 'file', 'effective layer is file')
    F.eq(store:is_dirty(), false, 'clean immediately after load')

    store.registry:register({
        key = 'ext.demo.theme',
        type = 'enum',
        choices = { 'light', 'dark' },
        default = 'light',
        owner = 'ext:demo',
        access = 'owner'
    })
    store:apply_raw('script_opts', { ['player.scale'] = '1.5', ['core.readonly_flag'] = 'no' }, { silent = true })
    store:seal({ silent = true })

    F.eq(store:get('player.scale'), 1.5, 'script_opts overrides file')
    F.eq(store:get('core.readonly_flag'), false, 'readonly accepts script_opts init')
    F.eq(store:get('ext.demo.theme'), 'dark', 'pending file value applied on seal')
    F.eq(#diagnostics, 1, 'unknown key diagnostic emitted on seal')
    F.eq(diagnostics[1].code, 'unknown_key', 'ghost.key warned')
    F.eq(store:is_dirty(), false, 'still clean after seal')

    local ok, err = store:set('core.readonly_flag', true, { actor = 'user_ui', source = 'user_ui' })
    F.eq(ok, false, 'readonly write denied at runtime')
    F.ok(tostring(err):find('readonly', 1, true) ~= nil, 'readonly error message')

    ok = store:set('ext.demo.theme', 'light', { actor = 'ext:other', source = 'extension:other' })
    F.eq(ok, false, 'owner key denied to other extension')
    ok = store:set('ext.demo.theme', 'light', { actor = 'ext:demo', source = 'extension:demo' })
    F.eq(ok, true, 'owner key writable by owner')
    F.eq(store:is_dirty(), true, 'user edit marks store dirty')

    ok = store:set_transient('player.scale', 2.0, { actor = 'user_ui', source = 'user_ui' })
    F.eq(ok, true, 'transient write accepted')
    F.eq(store:get('player.scale'), 2.0, 'transient overrides script_opts and user')
    F.eq(store:effective_layer('player.scale'), 'transient', 'effective layer transient')
    F.eq(store:is_key_dirty('player.scale'), false, 'transient never marks key dirty')

    local save_ok = store:save()
    F.eq(save_ok, true, 'explicit save succeeds')
    F.eq(store:is_dirty(), false, 'clean after save')
    local snap = backend:snapshot()
    F.eq(snap['ext.demo.theme'], 'light', 'saved value written to backend')
    F.eq(snap['player.scale'], '1.25', 'transient value NOT persisted to backend')

    store:set('ext.demo.theme', 'dark', { actor = 'user_ui', source = 'user_ui' })
    F.eq(store:is_dirty(), true, 'dirty before discard')
    local restored = store:discard_unsaved()
    F.eq(restored, 1, 'one dirty key restored')
    F.eq(store:get('ext.demo.theme'), 'light', 'discard restores saved value')
    F.eq(store:is_dirty(), false, 'clean after discard')

    store:reset('ext.demo.theme', { actor = 'user_ui', source = 'reset' })
    F.eq(store:get('ext.demo.theme'), 'light', 'reset falls back to default')
    F.eq(store:is_key_dirty('ext.demo.theme'), true, 'reset of persisted key marks dirty for removal')
    store:save()
    F.eq(backend:snapshot()['ext.demo.theme'], nil, 'reset key removed from backend on save')
    F.eq(store:is_dirty(), false, 'clean after removal save')

    store:reset('player.scale', { transient_only = true })
    F.eq(store:get('player.scale'), 1.5, 'transient_only falls back to script_opts')
end)

F.test('reset_namespace and reset_all skip readonly/unauthorized keys cleanly', function ()
    local store = ConfigStore()
    store.registry:register({ key = 'player.a', type = 'number', default = 1 })
    store.registry:register({ key = 'player.b', type = 'number', default = 2, access = 'readonly' })
    store.registry:register(
        { key = 'ext.alpha.x', type = 'number', default = 3, owner = 'ext:alpha', access = 'owner' }
    )
    store:set('player.a', 10, { actor = 'user_ui' })
    store:set('ext.alpha.x', 30, { actor = 'ext:alpha' })

    local count, keys = store:reset_namespace('ext.alpha', { actor = 'ext:beta' })
    F.eq(count, 0, 'unauthorized actor skips owner keys in reset_namespace')
    F.eq(store:get('ext.alpha.x'), 30, 'owner value untouched')

    count, keys = store:reset_all({ actor = 'user_ui' })
    F.eq(count, 2, 'user_ui resets writable keys and skips readonly')
    F.eq(keys[1], 'ext.alpha.x', 'sorted reset key 1')
    F.eq(keys[2], 'player.a', 'sorted reset key 2')
    F.eq(store:get('player.a'), 1, 'player.a back to default')
    F.eq(store:get('ext.alpha.x'), 3, 'ext.alpha.x back to default')
end)

F.test('batch is atomic on error, coalesces events, orders phases and filters by scope/source/layer', function ()
    local store = ConfigStore()
    store.registry:register({ key = 'player.vol', type = 'number', default = 50 })
    store.registry:register({ key = 'player.mute', type = 'boolean', default = false })
    store.registry:register({ key = 'ext.demo.flag', type = 'boolean', default = false })

    local trace = {}
    store:on_any(function (ev)
        trace[#trace + 1] = 'ext:' .. ev.key .. ':' .. tostring(ev.old_value) .. '->' .. tostring(ev.new_value)
    end, { phase = 'extension', ignore_sources = { 'internal_sync' } })
    store:on_prefix('player', function (ev)
        trace[#trace + 1] = 'ui:' .. ev.key .. ':' .. tostring(ev.old_value) .. '->' .. tostring(ev.new_value)
    end, { phase = 'ui' }
    )
    store:on_key('player.vol', function (ev)
        trace[#trace + 1] = 'internal:' .. ev.key .. ':' .. tostring(ev.old_value) .. '->' .. tostring(ev.new_value)
    end, { phase = 'internal' }
    )

    F.raises(function ()
        store:batch(function ()
            store:set('player.vol', 80, { source = 'user_ui' })
            error('boom')
        end)
    end, 'boom', 'batch propagates callback error')
    F.eq(store:get('player.vol'), 50, 'failed batch rolled back state')
    F.eq(#trace, 0, 'failed batch fired zero listeners')

    store:batch(function ()
        store:set('player.vol', 60, { source = 'user_ui' })
        store:set('player.vol', 75, { source = 'user_ui' })
        store:set('ext.demo.flag', true, { source = 'internal_sync' })
    end)

    F.eq(trace[1], 'internal:player.vol:50->75', 'phase 1 internal coalesced')
    F.eq(trace[2], 'ui:player.vol:50->75', 'phase 2 ui prefix matched')
    F.eq(trace[3], 'ext:player.vol:50->75', 'phase 3 extension matched and ignored internal_sync')
    F.eq(#trace, 3, 'exact listener count')
end)

F.test('listener re-entrancy drains iteratively and catches infinite loops', function ()
    local store = ConfigStore()
    store.registry:register({ key = 'a.one', type = 'number', default = 0 })
    store.registry:register({ key = 'a.two', type = 'number', default = 0 })

    local order = {}
    local sub1 = store:on_key('a.one', function (ev)
        order[#order + 1] = 'one:' .. tostring(ev.new_value)
        if ev.new_value == 1 then
            store:set('a.two', 2, { source = 'reaction' })
        end
    end)
    local sub2 = store:on_key('a.two', function (ev)
        order[#order + 1] = 'two:' .. tostring(ev.new_value)
    end)

    store:set('a.one', 1)
    F.eq(order[1], 'one:1', 'first event delivered')
    F.eq(order[2], 'two:2', 're-entrant event queued and delivered cleanly')
    F.eq(sub1:dispose(), true, 'dispose active subscription')
    F.eq(sub1:dispose(), false, 'dispose idempotent')
    sub2:dispose()
    F.eq(store:subscription_count(), 0, 'all subscriptions cleaned up')

    local loop_sub = store:on_key('a.one', function (ev)
        store:set('a.one', ev.new_value + 1)
    end)
    F.raises(function ()
        store:set('a.one', 2)
    end, 're-entrancy', 'infinite re-entrant loop caught')
    loop_sub:dispose()
end)
