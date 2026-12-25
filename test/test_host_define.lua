-- The mpv define host, with `mp` stubbed out.
---@namespace test.hostdefine
---@using elxosc

-- `host/mpv_define.lua` requires `mp`; the suite replaces it with a tiny fake so
-- the window policy and the routing can be checked without mpv.
-- See the note in test_widget.lua: the `std.class` / optional-ownership
-- diagnostics are disabled across the suite.generic-constraint-mismatch
---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require('framework')
local std = require('elxlibs.std')

local text_layout = require('src.text.text_layout')
local constraints_mod = require('src.layout.constraints')
local render_owner = require('src.render.render_owner')
local binding_mod = require('src.widgets.binding')
local slot_mod = require('define.src.slot')
local player_context = require('player.src.context')
local layout_widgets = require('widgets')
local basic_widgets = require('material')

local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local SlotSpec = slot_mod.SlotSpec
local SlotWrap = slot_mod.SlotWrap
local PlayerStore = player_context.PlayerStore
local Column = layout_widgets.Column
local Text = basic_widgets.Text

-- Deterministic measurer: half the font size per character (see test_widget.lua).
---@class FixedLayout: TextLayout
---@overload fun(): self
local FixedLayout = std.class.new('FixedLayout', text_layout.TextLayout)
function FixedLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(
    FixedLayout() --[[@as TextLayout]]
)

-- == the `mp` fake =========================================================

local mp_stub = require('mp_stub')
mp_stub.install()

local fake = mp_stub.fake
local reset_fake = mp_stub.reset

reset_fake()

local mpv_define = require('host.mpv_define')
local MpDefine = mpv_define.MpDefine

---@param root Widget
---@return Widget
local function scaffold(root)
    return Column({
        children = {
            SlotWrap(SlotSpec({ id = 'slot', allow = { 'set' }, default_op = 'set' })),
            root
        }
    })
end

---@param widget Widget
local function mount(widget)
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(widget, owner)
    owner:set_viewport(Constraints.loose(1000, 1000))
    owner:layout()
    return owner, binding
end

---@return table<string, function> log
local function dispatcher()
    ---@type table<string, function>
    local log = {}
    for name, cb in pairs(fake.log) do
        if name == 'define_start' or name == 'define' or name == 'define_end' then
            log[name] = cb
        end
    end
    F.ok(log.define_start ~= nil, 'define_start registered')
    F.ok(log.define ~= nil, 'define registered')
    F.ok(log.define_end ~= nil, 'define_end registered')
    return log
end

-- == the `mp` module =======================================================

F.section('host define: the mp module')

F.test('automatic UI language respects frontend, message locale and explicit player choice', function ()
    local locales = require 'host.mpv_locales'
    local resources = require 'player.src.localizations'
    local store = require('config.src.store').ConfigStore()
    require('player.src.config_schema').register_defaults(store.registry)
    local env = { LC_ALL = 'C.UTF-8', LC_MESSAGES = 'zh_CN.UTF-8', LANG = 'fr_CA@euro' }
    local function detect()
        return locales.detect(store, function (name) return env[name] end)
    end
    F.eq(detect(), 'en', 'C locale takes precedence over other variables')
    env.LC_ALL = ''
    F.eq(detect(), 'zh-CN', 'message locale wins over LANG')
    env.LC_MESSAGES = ''
    F.eq(detect(), 'fr-CA', 'strip locale modifier')
    require('player.src.mpv_config_schema').register_mpvnet_defaults(store.registry)
    store:seal({ silent = true })
    F.eq(detect(), 'fr-CA', 'system is not a language tag')
    store:set('mpvnet.language', 'zh_Hans', { actor = 'user_ui', source = 'user_ui' })
    F.eq(detect(), 'zh-Hans', 'frontend wins over environment')
    local languages = resources.create({ auto = detect(), names = {}, domains = {} })
    F.eq(resources.message(languages, store, 'controls.settings'), '设置', 'automatic selection')
    store:set('core.locale', 'en', { actor = 'user_ui', source = 'user_ui' })
    F.eq(resources.message(languages, store, 'controls.settings'), 'Settings', 'manual choice wins')
    F.eq(store:get('mpvnet.language'), 'zh_Hans', 'frontend preference unchanged')
end)

F.test('scoped language resources follow payload transactions and inspect only exact user messages', function ()
    reset_fake()
    local define = MpDefine({
        language_packs = {
            auto = 'en',
            names = { fr = 'Français', de = 'Deutsch', it = 'Italiano' },
            domains = { ['extension.alpha'] = { fr = { open = 'Personnel', count = '{n}' }, it = {} } }
        }
    })
    local session = define.session
    F.ok(session.modules:is_protected('i18n'), 'facade protected')
    session:define_start()
    session:define(
        'alpha',
        [[
        import_as('i18n').register({ locales = { en = { open = 'Stale' } } })
        error('reject this payload')
    ]]
    )
    F.eq(#define.translations, 0, 'failed declarations rolled back')
    session:define(
        'alpha',
        [[
        lang = import_as('i18n')
        local en = { open = 'Open', close = 'Close', count = '{count}' }
        lang.register({ locales = { en = en, fr = { close = 'Fermer' } } })
        en.open = 'Changed'
        report = lang.inspect('FR')
    ]]
    )
    session:define(
        'beta', [[
        import_as('i18n').register({ locales = { en = { open = 'Independent' } } })
    ]]
    )
    session:define_end()
    F.eq(#define.translations, 2, 'one committed delegate per scope')
    local env = session:env_for('alpha')
    F.eq(env.report.covered[1], 'open', 'direct coverage')
    F.eq(env.report.missing[1], 'close', 'defaults do not count')
    F.eq(env.report.invalid[1], 'count', 'parameter mismatch')
    env.report.covered[1] = 'changed'
    F.eq(env.lang.inspect('fr').covered[1], 'open', 'independent report')
    F.ok(not env.lang.inspect('fr-CA').file_exists, 'no regional file')
    F.ok(env.lang.inspect('de').file_exists and not env.lang.inspect('de').exists, 'no domain')
    F.ok(env.lang.inspect('it').exists, 'present empty domain')
    local Locale = require('src.foundation.locale').Locale
    F.eq(define.translations[1]:translate(Locale('en'), 'open'), 'Open', 'copied declaration')
    F.eq(define.translations[1]:translate(Locale('fr'), 'open'), 'Personnel', 'override')
    F.eq(define.translations[2]:translate(Locale('fr'), 'open'), 'Independent', 'other scope isolated')
    F.raises(function ()
        env.lang.register({ locales = { en = {} } })
    end, 'RuntimeError', 'no registration after commit')
    define:shutdown()
end)

F.test('the module exposes props and is protected', function ()
    reset_fake()
    local define = MpDefine()
    local mp_env = {}
    define.session.modules:import_into('mp', mp_env, 'scope_a')
    F.eq(mp_env.get_prop('pause'), 'native:pause', 'data module flattened')
    F.ok(mp_env.set_prop ~= nil, 'set_prop')
    F.eq(define.session.modules:is_protected('mp'), true, 'script cannot replace it')
end)

F.test('the loader installs scope-specific on_message / emit', function ()
    reset_fake()
    local define = MpDefine()
    define.session:define_start()
    local env = define.session:define(
        'scope.a', [[
        host = require('mp')
        host.on_message(function () end)
    ]]
    )
    define.session:define_end()
    F.ok(fake.log['elxosc-ext-scope%2Ea'] ~= nil, 'escaped scope address registered')
    F.eq(fake.log['scope.a'], nil, 'no unqualified receiver')
    env.host.emit('hello', 'world')
    F.eq(fake.commands[1][1], 'script-message', 'emit uses script-message')
    F.eq(fake.commands[1][2], 'elxosc-event-scope%2Ea', 'outbound event does not loop back')
    define:shutdown()
end)

F.test('settings and a retried namesake own separate receivers and disposable handles', function ()
    reset_fake()
    local scope = 'elxosc-settings'
    local address = 'elxosc-ext-elxosc-settings'
    local hits = { settings = 0, stale = 0, live = 0 }
    local mp = require 'mp'
    mp.register_script_message(scope, function ()
        hits.settings = hits.settings + 1
    end)
    local saved = {}
    local define = MpDefine({
        builtins = {
            hits = hits,
            saved = saved,
            error = error,
            pcall = pcall,
            capture = function () return fake.log[address] end
        }
    })
    F.ok(
        define:register(
            scope,
            [[
        saved.mp = require('mp')
        saved.config = require('config')
        saved.language = require('i18n')
        saved.old = saved.mp.on_message(function () hits.stale = hits.stale + 1 end)
        saved.dispatch = capture()
        error('retry after installing a receiver')
    ]]
        ), 'original submitted'
    )
    F.ok(
        define:register(
            scope,
            [[
        saved.message = pcall(saved.mp.on_message, function () end)
        saved.registration = pcall(saved.config.register_many, {})
        saved.mount, saved.reason = pcall(saved.config.use_storage, {})
        saved.translation = pcall(saved.language.register, { locales = { en = { open = 'Open' } } })
        local host = require('mp')
        saved.new = host.on_message(function () hits.live = hits.live + 1 end)
        saved.duplicate = pcall(host.on_message, function () end)
    ]]
        ), 'retry submitted'
    )
    define:close()
    F.eq(#fake.commands, 1, 'one terminal notification')
    F.eq(fake.commands[1][4], scope, 'original scope in notification')
    F.eq(fake.commands[1][5], 'ready', 'retry succeeded')
    F.eq(fake.commands[1][6], address, 'actual receiver advertised')
    F.eq(saved.message, false, 'old message installer expired')
    F.eq(saved.registration, false, 'old registration expired')
    F.ok(not saved.mount and tostring(saved.reason):find('outside the active attempt'), 'old storage installer expired')
    F.eq(saved.translation, false, 'old language installer expired')
    F.eq(saved.duplicate, false, 'duplicate receiver rejected')
    F.ok(not saved.old:is_active() and not saved.old:dispose() and not saved.old:dispose(), 'old handle is inert')
    F.ok(saved.new:is_active(), 'new subscription survives stale disposal')
    saved.dispatch()
    fake.log[scope]()
    fake.log[address]()
    F.eq(hits.stale, 0, 'discarded callback ignored')
    F.eq(hits.settings, 1, 'settings still reachable')
    F.eq(hits.live, 1, 'retry receives exactly once')
    define:shutdown()
    F.eq(fake.log[address], nil, 'extension receiver released')
    fake.log[scope]()
    F.eq(hits.settings, 2, 'settings still owned by host')
end)

F.test('on_prop forwards to mp.observe_property', function ()
    reset_fake()
    local define = MpDefine()
    local mp_env = {}
    define.session.modules:import_into('mp', mp_env, 'scope_a')
    mp_env.on_prop('pause', function () end)
    F.eq(#fake.events, 1, 'observed once')
    F.eq(fake.events[1].name, 'pause', 'the requested property')
end)

F.test('on_prop returns a disposable observer', function ()
    reset_fake()
    local define = MpDefine()
    local mp_env = {}
    define.session.modules:import_into('mp', mp_env, 'scope_a')
    local callback = function () end
    local subscription = mp_env.on_prop('pause', callback)
    F.ok(subscription:is_active(), 'observer starts active')
    F.ok(subscription:dispose(), 'observer disposes')
    F.ok(not subscription:dispose(), 'observer disposal is idempotent')
    F.ok(fake.unobserved[1] ~= callback, 'observer uses an owned forwarding callback')
    F.eq(fake.unobserved[1], fake.events[1].cb, 'released the exact registered observer')
end)

F.test('rollback and shutdown revoke all retained subscription factories', function ()
    reset_fake()
    local saved = {}
    local define = MpDefine({ builtins = { saved = saved, pcall = pcall } })
    local make = [[
        local mp, player, config = require('mp'), require('player'), require('config')
        local function listen()
            local function noop() end
            return {
                (pcall(mp.on_prop, 'pause', noop)), (pcall(mp.on_event, 'file-loaded', noop)),
                (pcall(player.on_update, noop)), (pcall(config.on_any, noop))
            }
        end
    ]]
    define:register('retry', make .. 'saved.old = listen; missing()')
    define:register('retry', make .. 'saved.during = saved.old(); saved.live = listen')
    define:close()
    local function check(values, expected)
        for i = 1, 4 do
            F.eq(values[i], expected, 'subscription ' .. i)
        end
    end
    check(saved.during, false)
    check(saved.old(), false)
    F.eq(#fake.events, 0, 'no observer from rolled back candidate')
    check(saved.live(), true)
    define:shutdown()
    check(saved.old(), false)
    check(saved.live(), false)
    F.eq(#fake.events, 1, 'only the committed owner registered')
    F.eq(#fake.unobserved, 1, 'released on shutdown')
    F.eq(fake.log['event:file-loaded'], nil, 'event released on shutdown')
end)

F.test('queued notifications reach only the live owner of a shared callback', function ()
    reset_fake()
    local hits = 0
    local function callback()
        hits = hits + 1
    end
    local define = MpDefine({ builtins = { shared = callback } })
    local subscribe = [[
        local host = require('mp')
        host.on_prop('pause', shared)
        host.on_event('file-loaded', shared)
    ]]
    local session = define.session
    session:define_start()
    session:define('provider', subscribe)
    local provider_prop, provider_event = fake.events[1].cb, fake.log['event:file-loaded']
    session:define('consumer', subscribe)
    local consumer_prop, consumer_event = fake.events[2].cb, fake.log['event:file-loaded']
    session:define_end()
    F.ok(provider_prop ~= consumer_prop and provider_event ~= consumer_event, 'individual registrations')
    provider_prop()
    provider_event()
    F.eq(hits, 2, 'live property and event forwarded')
    define:shutdown()
    provider_prop()
    provider_event()
    consumer_prop()
    consumer_event()
    F.eq(hits, 2, 'queued callbacks inert after shutdown')
end)

F.test('two Define hosts cannot replace each other at the same receiver address', function ()
    reset_fake()
    local function host()
        local define = MpDefine()
        define:register(
            'shared',
            [[
            hits = 0
            handle = require('mp').on_message(function () hits = hits + 1 end)
        ]]
        )
        define:close()
        return define
    end
    local first = host()
    local other = host()
    local env = first.session:env_for('shared')
    F.ok(other.session:failure_reason('shared'), 'second receiver rejected')
    other:shutdown()
    local address = 'elxosc-ext-shared'
    fake.log[address]()
    F.eq(env.hits, 1, 'conflicting host cannot remove owner')
    F.ok(env.handle:dispose(), 'release address')
    local next_host = host()
    first:shutdown()
    fake.log[address]()
    F.eq(next_host.session:env_for('shared').hits, 1, 'old shutdown cannot remove successor')
    next_host:shutdown()
end)

F.test('malformed message arity cannot set the first manifest', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    local send = fake.log.define
    send('only', 'bad = true', '{}', 'extra')
    send('fixed', 'bad = true', '{}', 'extra')
    send('fixed', 'corrected = true', '{"name":"Actual"}')
    define:close()
    F.ok(define.session:env_for('fixed').corrected, 'corrected manifest owns scope')
    F.eq(define.session:env_for('only').bad, nil, 'invalid message never executed')
    F.eq(fake.commands[2][5], 'failed', 'invalid-only sender got a terminal response')
    F.eq(fake.commands[2][7], 'not registered', 'reason available')
    define:shutdown()
end)

F.test('on_event returns a disposable observer', function ()
    reset_fake()
    local define = MpDefine()
    local mp_env = {}
    define.session.modules:import_into('mp', mp_env, 'scope_a')
    local subscription = mp_env.on_event('file-loaded', function () end)
    F.ok(subscription:is_active(), 'event observer starts active')
    F.ok(subscription:dispose(), 'event observer disposes')
    F.ok(not subscription:dispose(), 'event disposal is idempotent')
end)

F.section('host define: player module')

F.test('player module exposes read-only snapshots and subscriptions', function ()
    reset_fake()
    local store = PlayerStore({ value = 1 })
    local define = MpDefine({ player_store = store })
    local player_env = {}
    define.session.modules:import_into('player', player_env, 'scope_a')

    F.eq(player_env.get_snapshot().value, 1, 'current snapshot is readable')
    local updates = 0
    local subscription = player_env.on_update(function (snapshot, previous)
        updates = updates + snapshot.value - previous.value
    end)
    store:replace({ value = 3 })
    F.eq(updates, 2, 'subscription receives store updates')
    subscription:dispose()
    store:replace({ value = 4 })
    F.eq(updates, 2, 'disposed subscription is silent')
end)

-- == the window ============================================================

F.test('player import exposes explicit component identities and constructs Define content', function ()
    reset_fake()
    local define = MpDefine({ builtins = {} })
    local exports = require('player')
    local env = {}
    define.session.modules:import_into('player', env, 'extension')
    for name, value in pairs(exports) do
        F.eq(env[name], value, 'player export identity: ' .. name)
    end
    F.eq(env.geometry_for, nil, 'internal geometry is excluded')
    F.eq(env.default_controller, nil, 'internal assembly helper is excluded')
    F.eq(env.PlayerStore, PlayerStore, 'player package exposes the canonical store class')
    F.raises(function ()
        define.session.modules:publish('player', {})
    end, 'protected', 'player module remains protected')
    define:listen()
    local log = dispatcher()
    log.define_start()
    log.define(
        'extension',
        [[
        import('player')
        button = PlayerControlButton({ icon = 'toggle_on' })
        bind('slot', PlayerTooltip({ text = 'extension', child = button }))
    ]]
    )
    log.define_end()
    define:close()
    local owner, tree = mount(define:assemble(scaffold(Text('root'))))
    F.ok(owner.root ~= nil, 'imported controls mount through Define')
    F.eq(
        define.session:env_for('extension').button.__class, exports.PlayerControlButton,
        'Define uses the canonical class'
    )
    tree:dispose()
    define:shutdown()
end)

F.test('host collects standard packages and keeps builtins independent of registry additions', function ()
    reset_fake()
    local define = MpDefine({ builtins = {} })
    for _, package in ipairs(require('host.package_catalog').collect()) do
        F.ok(define.session.modules:is_protected(package.name), 'protected package: ' .. package.name)
        if package.name ~= 'player' then
            F.eq(define.session.modules:get(package.name), package.exports, 'canonical export table: ' .. package.name)
        end
    end
    F.eq(define.session.api.Text, nil, 'empty builtins override does not implicitly expose packages')
    define.session.modules:add('additional', { accidental_global = 42 })
    F.eq(define.session.api.accidental_global, nil, 'new module does not expand builtins')
    define:shutdown()
end)

F.test('default scope imports components while retaining class factories and protocol', function ()
    reset_fake()
    local define = MpDefine()
    for _, name in ipairs({
        'Text',
        'Button',
        'Color',
        'Widget',
        'PlayerScope',
        'SlotSpec',
        'material',
        'widgets',
        'player'
    }) do
        F.eq(define.session.api[name], nil, 'no implicit component or package: ' .. name)
    end
    define.session:define_start()
    define.session:define(
        'minimal',
        [[
        local widgets = require('widgets')
        local material = require('material')
        local host = import_as('mp')
        local Control = new_widget('minimal.Control')
        local ControlState = new_state('minimal.ControlState')
        function ControlState:build()
            return material.TextButton({ child = widgets.Text('explicit import') })
        end
        function Control:create_state()
            return ControlState()
        end
        mod('minimal.controls', { Control = Control })
        bind('slot', Control())
        host.set_prop('user-data/minimal-import', 'ready')
    ]]
    )
    local env = define.session:env_for('minimal')
    F.eq(env.Text, nil, 'local imports leave component names out of the scope')
    F.eq(env.widgets, nil, 'local packages are not injected')
    F.eq(env.new_widget, require('define.src.dsl').new_widget, 'default widget factory')
    F.eq(env.new_state, require('define.src.dsl').new_state, 'default state factory')
    F.ok(define.session.modules:has('ext.minimal.minimal%2Econtrols'), 'factory class publishes transactionally')
    define.session:define_end()
    local owner, tree = mount(define:assemble(scaffold(Text('root'))))
    F.ok(owner.root ~= nil, 'explicitly imported components mount with minimal builtins')
    tree:dispose()
    define:shutdown()
end)

F.test('default Lua utilities run in scopes and std imports preserve member identity', function ()
    reset_fake()
    local define = MpDefine()
    local canonical_std = std
    F.eq(define.session.api.std, nil, 'std is not a default builtin')
    F.eq(define.session.modules:get('std'), canonical_std, 'host registers the independent source table')
    define.session:define_start()
    define.session:define(
        'utilities',
        [[
        local imported_std = require('std')
        local namespaced_std = import_as('std')
        same_class = rawequal(imported_std.class, namespaced_std.class)
            and rawequal(imported_std.RuntimeError, namespaced_std.RuntimeError)
        local values = { 3, tonumber('7') }
        local sum = 0
        for _, value in ipairs(values) do
            sum = sum + value
        end
        result = tostring(math.floor(sum / 2)) .. ':' .. table.concat(values, ',')
        local ok, value = pcall(function() error('selected utility') end)
        caught = not ok and type(value) == 'string'
        imported_std.version = 'scope copy'
        copy_is_local = namespaced_std.version ~= imported_std.version
    ]]
    )
    define.session:define(
        'other',
        [[
        local standard = require('std')
        canonical_version = standard.version
        class_new = standard.class.new
    ]]
    )
    local env = define.session:env_for('utilities')
    local other = define.session:env_for('other')
    F.eq(env.result, '5:3,7', 'selected functions and library tables execute')
    F.eq(env.caught, true, 'pcall and error are usable')
    F.eq(env.same_class, true, 'std imports share class and exception objects')
    F.eq(env.copy_is_local, true, 'imported top-level fields do not edit another package copy')
    F.eq(env.std, nil, 'local import does not inject a std global')
    F.eq(other.std, nil, 'other scopes also import std explicitly')
    F.eq(other.canonical_version, canonical_std.version, 'import mutation did not reach canonical std')
    F.eq(other.class_new, canonical_std.class.new, 'registered member identity')
    F.eq(env.new_widget, require('define.src.dsl').new_widget, 'class factory remains available')
    define.session:define_end()
    define:shutdown()
end)

F.test('std remains explicitly importable with an empty builtins override', function ()
    reset_fake()
    local define = MpDefine({ builtins = {} })
    F.eq(define.session.api.std, nil, 'std package is independent of the builtins override')
    F.eq(define.session.api.math, nil, 'override replaces Lua library defaults')
    define.session:define_start()
    define.session:define(
        'std-package',
        [[
        local standard = require('std')
        class_new = standard.class.new
        import('std')
        canonical_class_new = class.new
    ]]
    )
    local env = define.session:env_for('std-package')
    F.eq(env.class_new, std.class.new, 'std package is independent of defaults')
    F.eq(env.canonical_class_new, std.class.new, 'flat import exposes canonical members')
    F.eq(env.std, nil, 'package import does not inject a nested std table')
    F.eq(env.require, env.import_as, 'flat import preserves the return-package protocol')
    F.raises(function ()
        define.session.modules:publish('std', {})
    end, 'RuntimeError', 'host std package is protected')
    define.session:define_end()
    define:shutdown()
end)

F.test('flattened standard widget import preserves the Define bind protocol', function ()
    reset_fake()
    local define = MpDefine({ builtins = {} })
    define.session:define_start()
    define.session:define(
        'widgets',
        [[
        original_bind = bind
        import('widgets')
        bind('slot', Text('standard package'))
    ]]
    )
    local env = define.session:env_for('widgets')
    F.eq(env.bind, env.original_bind, 'scope-aware bind remains available')
    F.eq(env.Text, Text, 'standard package keeps canonical constructors')
    define.session:define_end()
    local owner, tree = mount(define:assemble(scaffold(Text('root'))))
    F.ok(owner.root ~= nil, 'imported standard widgets mount through Define')
    tree:dispose()
    define:shutdown()
end)

F.test('import_as mp and player keep scope names local and owned subscriptions are cleaned', function ()
    reset_fake()
    local store = PlayerStore({ value = 1 })
    local define = MpDefine({ builtins = {}, player_store = store })
    define:listen()
    local log = dispatcher()
    log.define_start()
    log.define(
        'namespaced',
        [[
        host = import_as('mp')
        player_api = import_as('player')
        host.on_prop('pause', function() end)
        host.on_message(function() end)
        updated = 0
        player_api.on_update(function() updated = updated + 1 end)
        current = player_api.get_snapshot().value
    ]]
    )
    define:close()
    local env = define.session:env_for('namespaced')
    F.eq(env.get_prop, nil, 'mp names are not injected')
    F.eq(env.on_message, nil, 'loader names are not injected')
    F.eq(env.Timeline, nil, 'player names are not injected')
    F.eq(env.current, 1, 'player snapshot through namespaced package')
    F.ok(fake.log['elxosc-ext-namespaced'] ~= nil, 'scope message callback installed')
    store:replace({ value = 2 })
    F.eq(env.updated, 1, 'subscription receives updates')
    define:shutdown()
    F.eq(#fake.unobserved, 1, 'mp observer released')
    F.eq(fake.log['elxosc-ext-namespaced'], nil, 'scope message callback released')
    store:replace({ value = 3 })
    F.eq(env.updated, 1, 'player subscription released')
end)

F.section('host define: the window')

F.test('legacy messages defer execution and assembly to the deadline', function ()
    reset_fake()
    local define = MpDefine({ builtins = { Text = Text } })
    define:listen()
    local log = dispatcher()
    local sealed = 0
    define.on_sealed = function () sealed = sealed + 1 end

    log.define_start()
    log.define('scope_a', "bind('slot', Text('hi'))")
    log.define_end()

    F.ok(not define:is_sealed(), 'legacy end cannot seal')
    define:close()
    define:close()
    F.eq(define:is_sealed(), true, 'sealed')
    F.eq(sealed, 1, 'on_sealed fired')
    local assembled = assert((define:assemble(scaffold(Text('x')))))
    local owner = mount(assembled)
    F.eq(owner.root:children()[1].paragraph.text, 'hi', 'the bind landed')
end)

F.test('two independent senders share the deadline regardless of legacy markers', function ()
    reset_fake()
    local seen = {}
    local define = MpDefine({
        builtins = {
            record = function (id)
                seen[#seen + 1] = id
            end
        }
    })
    define:listen()
    local log = dispatcher()
    log.define_start()
    log.define('a', "record('bad'); missing()")
    log.define_end()
    log.define_end()
    log.define('b', "record('b')")
    log.define('a', "record('a')")
    log.define('a', "record('duplicate')")
    F.eq(#seen, 0, 'compilation has no payload effects')
    fake.log.define_status('a')
    F.eq(fake.commands[1][5], 'pending', 'no premature success')
    define:close()
    log.define('late', "record('late')")
    F.eq(table.concat(seen, ','), 'bad,a,b', 'first success in registration order, late call ignored')
    F.eq(#fake.commands, 3, 'one terminal notice per scope')
    F.eq(fake.commands[2][5], 'ready', 'retry publishes only success')
    F.eq(fake.commands[2][6], '', 'no receiver address without a handler')
    define:shutdown()
    F.eq(fake.log.define_status, nil, 'query released at shutdown')
end)

F.test('invalid registrations leave room for a correction; manifest values are copied', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    F.ok(not define:register('', 'x = 1'), 'scope required')
    F.ok(not define:register('a', 'x ='), 'syntax rejected')
    F.ok(not define:register('a', 'x = 1', '[]'), 'object required')
    F.ok(not define:register('a', 'x = 1', '{"name":null}'), 'JSON null is not an omitted name')
    F.ok(not define:register('a', 'x = 1', '{"version":null}'), 'JSON null is not an omitted version')
    F.ok(not define:register('a', 'x = 1', '{"requires":null}'), 'null is not an empty dependency map')
    F.ok(not define:register('a', 'x = 1', '{"provides":{"modules":null}}'), 'null exports rejected')
    F.ok(not define:register('fixed-provides', 'x = 1', '{"provides":[]}'), 'empty provides array rejected')
    F.ok(not define:register('fixed-provides', 'x = 1', '{"provides":{}}'), 'empty provides object rejected')
    F.ok(
        not define:register('unsafe-major', 'x = 1', '{"provides":{"modules":{"api":9007199254740993}}}'),
        'unsafe JSON major rejected'
    )
    F.ok(
        define:register('fixed-provides', "mod('api', {})", '{"provides":{"modules":["api"]}}'),
        'corrected declaration accepted after invalid empty containers'
    )
    F.ok(
        define:register('empty-module-list', 'x = true', '{"provides":{"modules":[]}}'),
        'empty module list is a valid declared interface set'
    )
    F.ok(not define:register('a', 'x = 1', '{} trailing'), 'trailing data rejected')
    F.ok(define:register('b', 'x = 3', '{"name":"null"}'), 'literal null string is a valid name')
    F.ok(define:register('c', 'x = 4', '{}'), 'empty object is a valid manifest')
    F.ok(define:register('dupe', 'x = 5', [[{"name":"A","n\u0061me":"B"}]]), 'escaped duplicate')
    F.ok(define:register('reverse', 'x = 6', [[{"name":"B","name":"A"}]]), 'reversed duplicate')
    F.ok(not define.session:register('a', 'x = 1', { unknown = true }), 'unknown manifest field rejected')
    local manifest = { name = 'A', version = '1' }
    F.ok(define.session:register('a', 'missing()', manifest), 'register first attempt')
    manifest.name = 'B'
    F.ok(not define.session:register('a', 'x = 1', manifest), 'conflicting name rejected')
    F.ok(define.session:register('a', 'x = 2', { version = '1', name = 'A' }), 'same declaration')
    define:close()
    F.eq(define.session:env_for('a').x, 2, 'corrected payload ran')
    F.eq(define.session:env_for('b').x, 3, 'string metadata accepted')
    F.eq(define.session:env_for('c').x, 4, 'missing fields accepted')
    F.ok(define.session:available('ext.fixed-provides.api'), 'corrected declaration publishes its module')
    F.eq(define.session:declared('dupe').name, 'B', 'last decoded key wins')
    F.eq(define.session:declared('reverse').name, 'A', 'duplicate keys depend on input order')
end)

F.test('unregistered scopes get one terminal notification unless corrected', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    local log = dispatcher()
    log.define('broken', 'x =')
    fake.log.define_status('broken')
    fake.log.define_status('broken')
    fake.log.define_status('missing')
    log.define('invalid', 'x = 1', '{"version":null}')
    log.define('fixed', 'x =')
    log.define('fixed', 'x = 2')
    log.define('fixed', 'x =', '[]')
    F.eq(#fake.commands, 3, 'bad registrations can be corrected before the deadline')
    F.eq(fake.commands[1][5], 'pending', 'registration still open')
    define:close()
    define:close()
    F.eq(#fake.commands, 7, 'one final notification per scope')
    local results = {}
    for index = 4, 7 do
        local command = fake.commands[index]
        results[command[4]] = command[5] .. ':' .. command[7]
    end
    F.eq(results.broken, 'failed:not registered', 'syntax rejection reaches a terminal state')
    F.eq(results.missing, 'failed:not registered', 'pending query is answered even without a submission')
    F.eq(results.invalid, 'failed:not registered', 'manifest rejection is reported without a query')
    F.eq(results.fixed, 'ready:', 'only the valid candidate counts')
    fake.log.define_status('broken')
    F.eq(fake.commands[8][5], 'failed', 'late query reports the same state')
    F.eq(fake.commands[8][7], 'not registered', 'late failure reason preserved')
    define:shutdown()
end)

F.test('shutdown before the deadline drops candidates and disables retained callbacks', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    local log = dispatcher()
    local query = fake.log.define_status
    log.define('a', 'x = 1')
    define:shutdown()
    log.define('b', 'x = 2')
    query('a')
    define:close()
    F.eq(define.session:env_for('a').x, nil, 'queued code never ran')
    F.eq(#fake.commands, 0, 'no stale notification')
end)

F.test('close seals and stops listening', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    dispatcher()
    -- a starter that never ended
    fake.log['define_start']()
    define:close()
    F.eq(define:is_sealed(), true, 'sealed despite the missing define_end')
    F.eq(fake.log['define'], nil, 'the handlers were unregistered')
end)

F.test('close is idempotent when the session is idle', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    define:close()
    define:close()
    F.eq(define.session.phase, 'sealed', 'idle close seals the session')
end)

F.test('shutdown disposes Define-owned host observers', function ()
    reset_fake()
    local define = MpDefine()
    local mp_env = {}
    define.session.modules:import_into('mp', mp_env, 'scope_a')
    local subscription = mp_env.on_prop('pause', function () end)
    F.ok(subscription:is_active(), 'observer is active before shutdown')
    F.ok(define:shutdown(), 'shutdown runs once')
    F.ok(not subscription:is_active(), 'observer is disposed by shutdown')
    F.ok(not define:shutdown(), 'shutdown is idempotent')
end)

F.test('a broken payload is logged, not raised', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    local log = dispatcher()
    log.define_start()
    log.define('scope_a', 'this is not lua')
    local logged = false
    for _, entry in ipairs(fake.messages) do
        if entry[1] == 'error' then logged = true end
    end
    F.eq(logged, true, 'reported through mp.msg.error')
    F.ok(define:register('scope_a', 'x = 1'), 'the window stays open for correction')
end)

F.test('failed payloads dispose host subscriptions created during staging', function ()
    reset_fake()
    local define = MpDefine()
    define:listen()
    local log = dispatcher()
    log.define_start()
    log.define(
        'scope_a',
        [[
        import('mp')
        subscription = on_prop('pause', function() end)
        missing_call()
    ]]
    )
    define:close()
    fake.log.define_status('scope_a')
    F.eq(fake.commands[2][5], 'failed', 'terminal failure available to late queries')
    F.eq(#fake.unobserved, 1, 'staged property observer is rolled back')
    F.ok(define.session:env_for('scope_a').subscription == nil, 'failed payload does not publish the subscription')
end)

F.test('typed example exports both packages and mounts direct and deferred content', function ()
    reset_fake()
    local file = assert(io.open('meta/examples/extension/extension.lua.tpl', 'r'))
    local code = file:read('*a')
    file:close()
    local define = MpDefine()
    define:listen()
    F.ok(define:register('example-ui', code), 'example compiles')
    define:close()
    F.ok(define.session.modules:has('ext.example-ui.example%2Econtrols'), 'controls published')
    F.ok(define.session.modules:has('ext.example-ui.example%2Elabels'), 'labels published')
    local root, diagnostics = define:assemble(require('player.src.composition').build_app_description())
    F.eq(#diagnostics, 0, 'no slot faults')
    F.eq(root.extension.children[1].initial, 5, 'cross-package label and constructor')
    F.eq(root.main.right_controls.children[1].key, 'example-counter', 'deferred button')
    define:shutdown()
end)

F.test('failed application assembly leaves the mounted default root usable and never retries', function ()
    for _, fail in ipairs({ true, false }) do
        reset_fake()
        local define = MpDefine()
        define:listen()
        define:close()
        local owner, binding = mount(Column({ children = { Text('default') } }))
        local description = SlotWrap(SlotSpec({
                id = 'app',
                builder = function ()
                    if fail then
                        error('application failure')
                    end
                end
            }))
        local result, diagnostics = define:assemble(description)
        if result then
            binding:set_root_widget(result)
        end
        F.eq(result, nil, 'host reports failure')
        F.eq(diagnostics[1].level, 'error', 'application diagnostic')
        F.eq(owner.root:children()[1].paragraph.text, 'default', 'default tree still attached')
        F.raises(function () define:assemble(description) end, 'already', 'one assembly attempt')
        binding:dispose()
        define:shutdown()
    end
end)

F.test('Define shutdown finishes remaining cleanup when a disposer throws', function ()
    reset_fake()
    local define = MpDefine()
    local env = {}
    define.session.modules:import_into('mp', env, 'cleanup')
    local subscription = env.on_prop('pause', function () end)
    define._disposers[#define._disposers + 1] = function ()
        error('extension cleanup failed')
    end
    F.raises(function ()
        define:shutdown()
    end, 'extension cleanup failed', 'original disposer error surfaced')
    F.ok(not subscription:is_active(), 'other observer still released')
    F.eq(#define._disposers, 0, 'disposer references cleared')
    F.ok(not define:shutdown(), 'failed cleanup cannot rerun disposers')
end)
