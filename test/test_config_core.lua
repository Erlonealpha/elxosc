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

F.section('config core: namespace/name/alias separation and storage routing')

F.test('ConfigItem separates namespace, name, key, aliases, and optional storage cleanly', function ()
    local from_ns = ConfigItem({
        namespace = 'player.layout',
        name = 'scale',
        type = 'number',
        default = 1.0,
        aliases = { 'old-scale', 'elxosc-scale' },
        storage = 'custom_slot'
    })
    F.eq(from_ns.key, 'player.layout.scale', 'canonical key derived from namespace + name')
    F.eq(from_ns.namespace, 'player.layout', 'namespace preserved')
    F.eq(from_ns.name, 'scale', 'name preserved')
    F.eq(#from_ns.aliases, 2, 'aliases field exposed')
    F.eq(from_ns.aliases[1], 'old-scale', 'first alias preserved')
    F.eq(from_ns.storage, 'custom_slot', 'explicit storage preserved')

    local matching_key = ConfigItem({
        namespace = 'mpv',
        name = 'volume',
        key = 'mpv.volume',
        type = 'number',
        default = 100
    })
    F.eq(matching_key.key, 'mpv.volume', 'explicit matching key accepted')

    local from_key = ConfigItem({ key = 'player.audio.mute', type = 'boolean', default = false })
    F.eq(from_key.namespace, 'player.audio', 'key-only registration splits namespace at last dot')
    F.eq(from_key.name, 'mute', 'key-only registration splits local name')

    local root_key = ConfigItem({ key = 'volume', type = 'number', default = 80 })
    F.eq(root_key.namespace, '', 'single-segment key has empty namespace')
    F.eq(root_key.name, 'volume', 'single-segment key name equals key')

    F.raises(function ()
        ConfigItem({ namespace = 'mpv', name = 'volume', key = 'other.volume', type = 'number', default = 100 })
    end, 'does not match', 'mismatched key vs namespace+name rejected')
    F.raises(function ()
        ConfigItem({ namespace = 'mpv', name = 'bad.name', type = 'number', default = 100 })
    end, 'invalid config name', 'dotted name rejected')
    F.raises(function ()
        ConfigItem({ namespace = 'mpv', type = 'number', default = 100 })
    end, 'invalid config name', 'namespace without name rejected')
    F.raises(function ()
        ConfigItem({ key = 'player.x', type = 'number', default = 1, storage = '' })
    end, 'storage', 'empty storage rejected')
end)

F.test('ConfigStore routes by longest prefix, explicit storage, key_mode, and per-slot pending_raw', function ()
    local default_backend = MemoryBackend({ initial = { ['player.scale'] = '1.25', ['unknown.default'] = '1' } })
    local mpv_backend = MemoryBackend({ initial = { volume = '75', hwdec = 'auto', ['unregistered-mpv'] = 'yes' } })
    local ext_backend = MemoryBackend({ initial = { ['ui.zoom'] = '1.5', enabled = 'yes' } })
    local nested_backend = MemoryBackend({ initial = { accent = '#00FF88' } })

    local diagnostics = {}
    local store = ConfigStore({
        backend = default_backend,
        on_diagnostic = function (diag)
            diagnostics[#diagnostics + 1] = diag
        end
    })
    store:load_backend({ silent = true })

    store:mount_storage({
        id = 'mpv',
        backend = mpv_backend,
        prefixes = { 'mpv' },
        key_mode = 'relative',
        ignore_unknown = true
    })
    store:mount_storage({
        id = 'ext:foo',
        backend = ext_backend,
        prefixes = { 'ext.foo' },
        key_mode = 'relative'
    })
    store:mount_storage({
        id = 'ext:foo:theme',
        backend = nested_backend,
        prefixes = { 'ext.foo.theme' },
        key_mode = 'relative'
    })

    store.registry:register({ key = 'player.scale', type = 'number', default = 1.0 })
    store.registry:register({ namespace = 'mpv', name = 'volume', type = 'number', default = 100 })
    store.registry:register({ namespace = 'ext.foo', name = 'enabled', type = 'boolean', default = false })
    store.registry:register({ namespace = 'ext.foo.ui', name = 'zoom', type = 'number', default = 1.0 })
    store.registry:register({ namespace = 'ext.foo.theme', name = 'accent', type = 'color', default = '#FFFFFF' })
    store.registry:register({ key = 'ext.foobar.flag', type = 'boolean', default = false })
    store.registry:register({
        namespace = 'player',
        name = 'pinned_hwdec',
        type = 'string',
        default = 'no',
        storage = 'mpv',
        alias = 'hwdec'
    })

    store:seal({ silent = true })

    F.eq(store:get('player.scale'), 1.25, 'default slot resolved')
    F.eq(store:get('mpv.volume'), 75, 'mpv relative slot resolved pending key')
    F.eq(store:get('ext.foo.enabled'), true, 'ext.foo relative single-segment resolved')
    F.eq(store:get('ext.foo.ui.zoom'), 1.5, 'ext.foo relative nested path resolved')
    F.eq(store:get('ext.foo.theme.accent'), '#00FF88', 'longest prefix ext.foo.theme beats ext.foo')
    F.eq(store:get('player.pinned_hwdec'), 'auto', 'explicit storage override resolves alias in mpv slot')

    local foobar_mount = store:resolve_storage('ext.foobar.flag')
    F.eq(foobar_mount and foobar_mount.id, 'default', 'ext.foo prefix does not match ext.foobar')
    F.eq(store:inspect('ext.foo.theme.accent').storage_id, 'ext:foo:theme', 'inspect exposes storage_id')

    -- Only unknown.default should warn; unregistered-mpv is ignored because mpv has ignore_unknown = true.
    F.eq(#diagnostics, 1, 'only non-ignored storage emits unknown_key warning')
    F.eq(diagnostics[1].code, 'unknown_key', 'unknown_key code')
    F.eq(diagnostics[1].key, 'unknown.default', 'unknown key from default slot')
    F.eq(diagnostics[1].storage_id, 'default', 'diagnostic carries storage_id')

    -- On-demand save only touches dirty backends
    store:set('mpv.volume', 60, { actor = 'user_ui', source = 'user_ui' })
    local ok, err = store:save()
    F.eq(ok, true, 'save succeeds: ' .. tostring(err))
    F.eq(mpv_backend.save_count, 1, 'dirty mpv backend saved')
    F.eq(default_backend.save_count, 0, 'clean default backend not touched')
    F.eq(ext_backend.save_count, 0, 'clean ext backend not touched')
    F.eq(mpv_backend:snapshot().volume, '60', 'mpv relative key written without prefix')

    -- Targeted save by storage and prefix
    store:set('player.scale', 1.5, { actor = 'user_ui', source = 'user_ui' })
    store:set('ext.foo.ui.zoom', 2.0, { actor = 'user_ui', source = 'user_ui' })
    ok = store:save({ storage = 'ext:foo' })
    F.eq(ok, true, 'targeted storage save succeeds')
    F.eq(ext_backend:snapshot()['ui.zoom'], '2', 'ext.foo nested relative key saved')
    F.eq(store:is_key_dirty('ext.foo.ui.zoom'), false, 'ext.foo key clean after targeted save')
    F.eq(store:is_key_dirty('player.scale'), true, 'untargeted default key remains dirty')

    ok = store:save({ prefix = 'player' })
    F.eq(ok, true, 'targeted prefix save succeeds')
    F.eq(default_backend:snapshot()['player.scale'], '1.5', 'prefix save persisted default key')
    F.eq(store:is_dirty(), false, 'all keys clean')
end)

F.test('relative storage rejects aliases that shadow another canonical key', function ()
    local store = ConfigStore()
    store:mount_storage({
        id = 'provider',
        backend = MemoryBackend({ initial = { old = '42' } }),
        prefixes = { 'ext.prov' },
        key_mode = 'relative'
    })
    store.registry:register({ namespace = 'ext.prov', name = 'count', type = 'number', default = 1, alias = 'old' })
    store.registry:register({ namespace = 'ext.prov', name = 'old', type = 'number', default = 2 })
    F.raises(function () store:seal() end, 'raw key', 'canonical and alias cannot claim the same stored value')
end)

F.test('ConfigStore handles name collisions, partial failures, readonly mounts, and rollback', function ()
    -- Name-mode collision detection at seal
    local name_store = ConfigStore()
    name_store:mount_storage({
        id = 'flat_names',
        backend = MemoryBackend(),
        prefixes = { 'ext.a', 'ext.b' },
        key_mode = 'name'
    })
    name_store.registry:register({ namespace = 'ext.a', name = 'scale', type = 'number', default = 1 })
    name_store.registry:register({ namespace = 'ext.b', name = 'scale', type = 'number', default = 2 })
    F.raises(function ()
        name_store:seal()
    end, 'collision', 'key_mode=name collision raises on seal')

    -- Partial failure atomicity & readonly mount & custom plain-table backend
    local good_backend = MemoryBackend()
    local bad_backend = MemoryBackend({ fail_save = 'disk full' })
    local custom_saved = {}
    local custom_backend = {
        load = function ()
            return { custom_flag = 'yes' }, {}
        end,
        save = function (_, payload)
            for key, val in pairs(payload.dirty_formatted) do
                custom_saved[key] = val
            end
            return true, nil
        end
    }

    local store = ConfigStore({ backend = good_backend })
    store:mount_storage({ id = 'bad', backend = bad_backend, prefixes = { 'bad' }, key_mode = 'relative' })
    store:mount_storage({ id = 'ro', backend = MemoryBackend(), prefixes = { 'ro' }, writable = false })
    store:mount_storage({ id = 'custom', backend = custom_backend, prefixes = { 'custom' }, key_mode = 'name' })

    store.registry:register({ key = 'core.a', type = 'number', default = 1 })
    store.registry:register({ namespace = 'bad', name = 'x', type = 'number', default = 1 })
    store.registry:register({ namespace = 'ro', name = 'y', type = 'number', default = 1 })
    store.registry:register({ namespace = 'custom', name = 'custom_flag', type = 'boolean', default = false })
    store:seal({ silent = true })

    F.eq(store:get('custom.custom_flag'), true, 'plain-table custom backend loaded')
    store:set('core.a', 2, { actor = 'user_ui' })
    store:set('bad.x', 9, { actor = 'user_ui' })
    store:set('custom.custom_flag', false, { actor = 'user_ui' })

    local ok, err, errors = store:save()
    F.eq(ok, false, 'partial save returns ok = false')
    F.ok(tostring(err):find('disk full', 1, true) ~= nil, 'first error surfaced')
    F.eq(errors and errors.bad, 'disk full', 'per-storage error map reports failed backend')
    F.eq(store:is_key_dirty('core.a'), false, 'successful default backend committed cleanly')
    F.eq(store:is_key_dirty('custom.custom_flag'), false, 'successful custom backend committed cleanly')
    F.eq(custom_saved.custom_flag, 'no', 'custom backend received name-mode key')
    F.eq(store:is_key_dirty('bad.x'), true, 'failed backend key remains dirty')

    store:set('ro.y', 5, { actor = 'user_ui' })
    local ro_ok, ro_err = store:save({ storage = 'ro' })
    F.eq(ro_ok, false, 'explicit save to read-only mount fails')
    F.ok(tostring(ro_err):find('read-only', 1, true) ~= nil, 'read-only error message')
    F.eq(store:is_key_dirty('ro.y'), true, 'read-only key remains dirty')

    -- Transaction rollback unmounts storage + clears pending_raw + restores file layer
    local tx_store = ConfigStore()
    tx_store.registry:register({ key = 'core.keep', type = 'number', default = 1 })
    local tx = tx_store:begin_transaction()
    tx_store:mount_storage({
        id = 'temp_slot',
        backend = MemoryBackend({ initial = { v = '42' } }),
        prefixes = { 'ext.temp' },
        key_mode = 'relative'
    })
    tx_store.registry:register({ namespace = 'ext.temp', name = 'v', type = 'number', default = 0 })
    tx_store:rollback_transaction(tx)
    F.eq(tx_store:get_storage('temp_slot'), nil, 'rolled back storage unmounted')
    F.eq(tx_store:has('ext.temp.v'), false, 'rolled back item removed')
    F.eq(tx_store.registry:pending_count('temp_slot'), 0, 'rolled back pending_raw cleared')
end)

F.test('transaction preflight rejects changed routes and borrowing a prior private mount', function ()
    local store = ConfigStore({ backend = MemoryBackend() })
    store.registry:register({ key = 'core.keep', type = 'number', default = 1 })
    store:apply_raw('file', { ['core.keep'] = '4', ['later.option'] = '5' })
    local tx = store:begin_transaction()
    store:mount_storage({
        id = 'steal',
        backend = MemoryBackend({ initial = { ['core.keep'] = '7' } }),
        prefixes = { 'core' }
    })
    F.eq(store:get('core.keep'), 7, 'proposed route loaded')
    F.raises(function () store:validate_transaction(tx) end, 'redirect', 'cannot reroute existing key')
    store:rollback_transaction(tx)
    F.eq(store:get('core.keep'), 4, 'file layer rolled back')
    F.ok(not store:is_dirty(), 'persistence baseline rolled back')
    F.eq(store.registry:pending_count('default'), 1, 'original pending bucket survives')
    F.raises(function () store:commit_transaction(tx) end, 'active', 'expired token rejected')
    tx = store:begin_transaction()
    store:mount_storage({ id = 'private', backend = MemoryBackend(), prefixes = { 'ext.private' } })
    store:validate_transaction(tx)
    store:commit_transaction(tx)
    for _, spec in ipairs({ { key = 'other.x', storage = 'private' }, { key = 'ext.private.y' } }) do
        tx = store:begin_transaction()
        store.registry:register({ key = spec.key, type = 'number', default = 2, storage = spec.storage })
        F.raises(function () store:validate_transaction(tx) end, 'not open', 'reject explicit and implicit borrowing')
        store:rollback_transaction(tx)
    end
    store.registry:register({ key = 'later.option', type = 'number', default = 0 })
    store:seal()
    F.eq(store:get('later.option'), 5, 'initial pending value resolved')
end)
