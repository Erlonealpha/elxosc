-- Definition sandbox: the env primitives, the module registry and the define
-- protocol. The framework owns none of the host services here — the `mp` module
-- below is built exactly the way a real host would build it.
---@namespace test.define
---@using elxosc

-- See the note in test_widget.lua: the `std.class` / optional-ownership
-- diagnostics are disabled across the suite.
---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require('framework')
local std = require('elxlibs.std')

local sandbox = require('define.src.sandbox')
local modules_mod = require('define.src.modules')
local define_mod = require('define.src.session')

local text_layout = require('src.text.text_layout')
local constraints_mod = require('src.layout.constraints')
local render_owner = require('src.render.render_owner')
local binding_mod = require('src.widgets.binding')
local slot_mod = require('define.src.slot')
local layout_widgets = require('widgets')
local basic_widgets = require('material')

local ModuleRegistry = modules_mod.ModuleRegistry
local DefineSession = define_mod.DefineSession
local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local SlotSpec = slot_mod.SlotSpec
local SlotWrap = slot_mod.SlotWrap
local CompositionAssembler = slot_mod.CompositionAssembler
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

---@param widget Widget
local function mount(widget)
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(widget, owner)
    owner:set_viewport(Constraints.loose(1000, 1000))
    owner:layout()
    return owner, binding
end

local function empty_slot(id)
    return SlotWrap(SlotSpec({ id = id, allow = { 'set' }, default_op = 'set' }))
end

-- == environment primitives ================================================

F.section('define: environment')

F.test('reads fall through to the api, writes stay in the env', function ()
    local env = sandbox.new_env({ marker = 'host' })
    F.eq(env.marker, 'host', 'api value visible')
    env.answer = 41
    env.answer = env.answer + 1
    F.eq(env.answer, 42, 'written into the env itself')
    F.eq(rawget(env, 'marker'), nil, 'api names are not copied in')
end)

F.test('a chunk runs against the env, not the globals', function ()
    local env = sandbox.new_env({ marker = 'host' })
    local chunk = sandbox.load_chunk('result = marker\nleak = 1', '@t', env)
    F.ok(chunk ~= nil, 'compiled')
    chunk()
    F.eq(env.result, 'host', 'chunk saw the api')
    F.eq(rawget(_G, 'leak'), nil, 'nothing escaped into _G')
end)

F.test('standard globals are not reachable', function ()
    local env = sandbox.new_env({})
    F.eq(sandbox.load_chunk('return string', '@t', env)(), nil, 'no string library')
    F.eq(sandbox.load_chunk('return _G', '@t', env)(), nil, 'no _G handle')
end)

F.test('protected names cannot be overwritten', function ()
    local env = sandbox.new_env({ bind = function () end }, { bind = true }, 'scope_a')
    F.raises(function ()
        env.bind = nil
    end, "define('scope_a')", 'guard reports the scope id')
end)

F.test('environments built from one api are independent', function ()
    local api = {}
    local a = sandbox.new_env(api)
    local b = sandbox.new_env(api)
    a.only_in_a = 1
    F.eq(rawget(b, 'only_in_a'), nil, 'b does not see a')
end)

F.test('a syntax error is reported by the caller', function ()
    local chunk, err = sandbox.load_chunk('this is not lua', '@t', {})
    F.eq(chunk, nil, 'no chunk')
    F.ok(err ~= nil, 'an error is returned')
end)

-- == module registry =======================================================

F.section('define: module registry')

F.test('import flattens a data module into the env', function ()
    local modules = ModuleRegistry()
    modules:add('mp', { get_prop = function (name) return 'v:' .. name end })
    local env = sandbox.new_env({})
    modules:import_into('mp', env, 's')
    F.eq(env.get_prop('pause'), 'v:pause', 'name available without a prefix')
end)

F.test('importing an unknown module raises ImportError', function ()
    F.raises(function ()
        ModuleRegistry():import_into('nope', sandbox.new_env({}), 's')
    end, 'ImportError', 'unknown module')
end)

F.test('import_as returns scope-loaded package data without populating a caller environment', function ()
    local modules = ModuleRegistry()
    local data = { greet = function () return 'hello' end, [1] = 'array entry' }
    modules:add('shared', data)
    modules:add_loader('shared', function (package, scope)
        package.scope = scope
        package.original = package.greet
    end)
    local package = modules:import_as('shared', 'first')
    F.eq(package[1], 'array entry', 'array members are preserved')
    F.eq(package.original, data.greet, 'loader sees exported data')
    F.eq(package.scope, 'first', 'loader receives importing scope')
    package[1] = 'local mutation'
    F.eq(data[1], 'array entry', 'returned package does not edit registry fields')
    F.eq(modules:import_as('shared', 'second').scope, 'second', 'scope packages are independent')
    F.raises(function () modules:import_as('missing', 'first') end, 'ImportError', 'missing package')
end)

F.test('standard descriptors register canonical data and reject duplicate or malformed packages', function ()
    local modules = ModuleRegistry()
    local data = { answer = 42 }
    modules_mod.register_package(modules, { name = 'standard', exports = data })
    F.eq(modules:get('standard'), data, 'registration retains canonical export table')
    F.ok(modules:is_protected('standard'), 'standard package is protected')
    F.raises(function ()
        modules_mod.register_package(modules, { name = 'ext.other.tools', exports = {} })
    end, 'reserved', 'a host descriptor cannot claim an extension identity')
    F.raises(function ()
        modules_mod.register_package(modules, { name = 'standard', exports = {} })
    end, 'duplicate', 'duplicate collection entries cannot silently replace a module')
    F.raises(function ()
        modules_mod.register_package(modules, { name = 'bad', exports = 4 })
    end, 'TypeError', 'invalid exports rejected')
    F.raises(function ()
        modules_mod.register_package(modules, { name = 'bad', exports = {}, loader = 4 })
    end, 'function', 'invalid loader rejected before registration')
    F.ok(not modules:has('bad'), 'failed descriptor does not mutate registry')
end)

F.test('Define import_as keeps names local, supports loader-only packages and transaction rollback', function ()
    local modules = ModuleRegistry()
    modules:add('shared', { value = 42 })
    modules:add_loader('scope', function (package, scope) package.id = scope end)
    local session = DefineSession({ modules = modules })
    session:define_start()
    session:define(
        'first',
        [[
        pkg = import_as('shared')
        scoped = import_as('scope')
        result = pkg.value
        no_injection = value == nil
    ]]
    )
    local env = session:env_for('first')
    F.eq(env.result, 42, 'package values are accessible')
    F.ok(env.no_injection, 'exports not injected into scope')
    F.eq(env.scoped.id, 'first', 'loader-only package supported')
    F.raises(function () env.import_as('shared') end, 'outside', 'payload boundary enforced')
    F.raises(function ()
        session:define(
            'bad',
            [[
            mod('staged', { answer = 10 })
            pkg = import_as('staged')
            missing_call()
        ]]
        )
    end, 'missing_call', 'failing payload rejected')
    F.eq(session:env_for('bad').pkg, nil, 'returned package reference rolled back')
    F.ok(not modules:has('ext.bad.staged'), 'staged publication rolled back')
    session:define('bad', "result = import_as('shared').value")
    F.eq(session:env_for('bad').result, 42, 'failed payload does not consume the scope')
end)

F.test('the loader runs after the copy and receives the scope id', function ()
    local modules = ModuleRegistry()
    modules:add('mp', { greet = function () return 'hi' end })
    modules:add_loader('mp', function (env, scope_id)
        local original = env.greet
        env.greet = function ()
            return original() .. ' from ' .. scope_id
        end
    end)
    local env = sandbox.new_env({})
    modules:import_into('mp', env, 'scope_a')
    F.eq(env.greet(), 'hi from scope_a', 'loader wrapped the imported name')
end)

F.test('a loader alone is a valid module', function ()
    local modules = ModuleRegistry()
    modules:add_loader('bare', function (env, scope_id)
        env.installed = scope_id
    end)
    local env = sandbox.new_env({})
    modules:import_into('bare', env, 's')
    F.eq(env.installed, 's', 'loader installed a name')
end)

F.test('publish refuses to shadow a protected module', function ()
    local modules = ModuleRegistry()
    modules:add('mp', {})
    modules:protect('mp')
    F.eq(modules:is_protected('mp'), true, 'protected')
    F.raises(function ()
        modules:publish('mp', {})
    end, 'RuntimeError', 'protected module')
end)

F.test('publish rejects a non-table payload', function ()
    F.raises(function ()
        ModuleRegistry():add(
            'x',
            'nope' --[[@as any]]
        )
    end, 'TypeError', 'module must be a table')
end)

F.test('has / get see data modules and loaders alike', function ()
    local modules = ModuleRegistry()
    modules:add('data', { a = 1 })
    modules:add_loader('loader', function () end)
    F.eq(modules:has('data'), true, 'data module')
    F.eq(modules:has('loader'), true, 'loader-only module')
    F.eq(modules:has('nope'), false, 'unknown')
    F.eq(modules:get('data').a, 1, 'payload')
end)

-- == define protocol =======================================================

F.section('define: protocol')

F.test('builtins are readable from every scope', function ()
    local session = DefineSession({ builtins = { Text = Text, answer = 42 } })
    session:define_start()
    session:define('s', 'label = Text(answer)')
    local env = session:env_for('s')
    F.eq(env.answer, 42, 'builtin visible')
    F.ok(env.label ~= nil, 'builtin constructible')
end)

F.test('a scope keeps its first payload only', function ()
    local session = DefineSession()
    session:define_start()
    session:define('s', 'count = 1')
    session:define('s', 'count = count + 1')
    F.eq(session:env_for('s').count, 1, 'duplicate payload is ignored')
end)

F.test('the phase is refcounted: every starter must end', function ()
    local session = DefineSession()
    session:define_start()
    session:define_start()
    F.eq(session.phase, 'defining', 'two starters, still open')
    session:define_end()
    F.eq(session.phase, 'defining', 'one starter left')
    session:define_end()
    F.eq(session.phase, 'sealed', 'every starter ended')
end)

F.test('define_start after the seal raises', function ()
    local session = DefineSession()
    session:define_start()
    session:define_end()
    F.raises(function ()
        session:define_start()
    end, 'RuntimeError', 'sealed session')
end)

F.test('define_end without a starter raises', function ()
    local session = DefineSession()
    F.raises(function ()
        session:define_end()
    end, 'RuntimeError', 'idle session')
end)

F.test('define_end after the seal raises', function ()
    local session = DefineSession()
    session:define_start()
    session:define_end()
    F.raises(function ()
        session:define_end()
    end, 'RuntimeError', 'already sealed')
end)

F.test('define is rejected outside the define phase', function ()
    local session = DefineSession()
    F.raises(function ()
        session:define('s', 'x = 1')
    end, 'RuntimeError', 'idle session')
    session:define_start()
    session:define_end()
    F.raises(function ()
        session:define('s', 'x = 1')
    end, 'RuntimeError', 'sealed session')
end)

F.test('a bad payload is reported with its scope id', function ()
    local session = DefineSession()
    session:define_start()
    F.raises(function ()
        session:define('scope_a', 'this is not lua')
    end, "define('scope_a')", 'syntax errors carry the scope id')
end)

F.test('on_error intercepts a broken payload', function ()
    local session = DefineSession()
    local caught
    session.on_error = function (scope_id, err)
        caught = { scope_id = scope_id, err = err }
    end
    session:define_start()
    session:define('s', 'this is not lua')
    F.eq(caught.scope_id, 's', 'scope id forwarded')
    F.ok(caught.err ~= nil, 'error forwarded')
end)

-- == mod / import / bind ===================================================

F.section('define: mod / import / bind')

F.test('module exports are explicit, scoped, isolated and available in source order', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:define_start()
    F.raises(function ()
        session:define('s', "mod('implicit')")
    end, 'explicit', 'implicit environment publication rejected')
    F.raises(function ()
        session:define('s', "mod('ext.other.inline', {})")
    end, 'protected', 'cannot claim a qualified name')
    F.raises(function ()
        session:define('s', "mod('inline', {}); mod('inline', {})")
    end, 'duplicate', 'second publication rejected')
    F.ok(not session.modules:has('ext.s.inline'), 'duplicate rolls back the entire candidate')
    F.raises(function ()
        session:define('s', "require('inline'); mod('inline', {})")
    end, 'ImportError', 'later publication does not satisfy an earlier import')
    session:define(
        's',
        [[
        private = 'not exported'
        local exports = { value = 7, [1] = false, Text = Text, nested = {} }
        mod('inline', exports)
        exports.value = 10
        mine = require('inline')
        mine.value = 99
    ]]
    )
    F.raises(function ()
        session:define('t', "import('inline')")
    end, 'ImportError', 'no bare import from another scope')
    session:define(
        't',
        [[
        mod('inline', { value = 8 })
        other = require('ext.s.inline')
        own = require('inline')
        import('ext.s.inline')
    ]]
    )
    local env = session:env_for('t')
    F.eq(env.own.value, 8, 'same local name remains distinct')
    F.eq(env.value, 7, 'flat import uses published snapshot')
    F.eq(env.other[1], false, 'non-string keys and false preserved')
    F.eq(env.other.Text, Text, 'class identity preserved')
    F.eq(env.other.nested, session:env_for('s').mine.nested, 'nested identity preserved')
    F.eq(env.other.private, nil, 'scope environment is private')
end)

F.test('a provider can build a widget but only the consumer can register it', function ()
    local session = DefineSession({ builtins = { Text = Text, pcall = pcall } })
    session:define_start()
    session:define(
        'a',
        [[
        local function make() return Text('from a') end
        mod('helpers', {
            make = make,
            add = function () bind('slot', make()) end,
            export = mod,
            read = require
        })
    ]]
    )
    local env = session:define(
        'b',
        [[
        local lib = require('ext.a.helpers')
        added = pcall(lib.add)
        exported = pcall(lib.export, 'extra', {})
        read = pcall(lib.read, 'helpers')
        bind('slot', lib.make())
    ]]
    )
    session:define_end()
    F.eq(env.added, false, 'provider cannot bind while consumer runs')
    F.eq(env.exported, false, 'provider cannot publish through another attempt')
    F.eq(env.read, false, 'captured import cannot see a different transaction')
    F.eq(#session:contribution_snapshot(), 1, 'one contribution')
    F.eq(session:contribution_snapshot()[1].scope_id, 'b', 'caller supplied bind')
end)

F.test('failed candidate closures cannot borrow a later attempt of the same scope', function ()
    local shared = {}
    local session = DefineSession({ builtins = { shared = shared, pcall = pcall, Text = Text } })
    session.on_error = function () end
    session:register(
        'retry',
        [[
        shared.add = bind
        shared.publish = mod
        shared.read = import
        missing()
    ]]
    )
    session:register(
        'retry',
        [[
        added = pcall(shared.add, 'other', Text('stale'))
        published = pcall(shared.publish, 'extra', {})
        mod('good', { marker = 1 })
        read = pcall(shared.read, 'good')
        bind('slot', Text('current'))
    ]]
    )
    session:finish_registration(function () end)
    local env = session:env_for('retry')
    F.eq(env.added, false, 'old bind invalid')
    F.eq(env.published, false, 'old mod invalid')
    F.eq(env.read, false, 'old import invalid')
    F.eq(#session:contribution_snapshot(), 1, 'only current bind succeeded')
    F.ok(not session.modules:has('ext.retry.extra'), 'no stale export')
end)

F.test('extension names use reversible canonical segments', function ()
    F.eq(modules_mod.qualify('a.b', 'c'), 'ext.a%2Eb.c', 'scope dot')
    F.eq(modules_mod.qualify('a', 'b.c'), 'ext.a.b%2Ec', 'local dot')
    F.eq(modules_mod.qualify('user', 'snap'), 'ext.user.snap', 'user scope remains an extension')
    local id = modules_mod.qualify('sub-titles.字幕', 'a%2Eb_c')
    local scope, name = modules_mod.split_name(id)
    F.eq(scope, 'sub-titles.字幕', 'UTF-8 scope round trip')
    F.eq(name, 'a%2Eb_c', 'literal escape round trip')
    for _, invalid in ipairs({ 'ext..x', 'ext.a.b.c', 'ext.a.%61', 'ext.a.%2e', 'ext.a.%', 'ext.a.%00' }) do
        F.eq(modules_mod.split_name(invalid), nil, 'invalid name ' .. invalid)
    end
end)

F.test('require returns scoped packages without injecting exports and survives flat imports', function ()
    local modules = ModuleRegistry()
    local shared = { marker = false, nested = {}, [1] = 'first' }
    modules:add('shared', shared)
    modules:add_loader('shared', function (package, scope_id)
        package.scope = scope_id
    end)
    local session = DefineSession({ modules = modules })
    F.eq(session.api.require, nil, 'no dynamic import on shared builtins')
    session:define_start()
    for _, scope_id in ipairs({ 'first', 'second' }) do
        session:define(
            scope_id,
            [[
            package = require('shared')
            marker_before = marker
            import('shared')
            package_after = require('shared')
        ]]
        )
        local env = session:env_for(scope_id)
        F.eq(env.marker_before, nil, 'require does not inject exports')
        F.eq(env.package.marker, false, 'returned false member')
        F.eq(env.package[1], 'first', 'returned array member')
        F.eq(env.package.nested, shared.nested, 'nested member identity')
        F.eq(env.package.scope, scope_id, 'loader receives the requiring scope')
        F.eq(env.package_after.scope, scope_id, 'require works after flat import')
        F.eq(env.require, env.import_as, 'flat import preserves returning alias')
        F.eq(env.marker, false, 'explicit import injects members')
    end
    F.eq(shared.scope, nil, 'scope loader does not mutate registered exports')
    F.raises(function ()
        session:env_for('first').require('shared')
    end, 'outside of its define payload', 'alias retains payload boundary')
end)

F.test('a host module imported by a chunk works end to end', function ()
    local modules = ModuleRegistry()
    modules:add('mp', { get_prop = function (name) return 'v:' .. name end })
    modules:add_loader('mp', function (env)
        env.on_message = function (cb) env.message_handler = cb end
    end)
    local session = DefineSession({ modules = modules })
    session:define_start()
    session:define(
        's', [[
        import('mp')
        pause = get_prop('pause')
        on_message(function() end)
    ]]
    )
    local env = session:env_for('s')
    F.eq(env.pause, 'v:pause', 'data module flattened')
    F.ok(env.message_handler ~= nil, 'loader installed a scope-aware function')
end)

F.test('the framework provides no host services of its own', function ()
    local session = DefineSession()
    session:define_start()
    F.raises(function ()
        session:define('s', 'on_message(function() end)')
    end, 'nil value', 'on_message only exists if a host module installs it')
end)

F.test('import outside a payload raises', function ()
    local session = DefineSession()
    F.raises(function ()
        session:env_for('s').import('mp')
    end, 'RuntimeError', 'no current env')
end)

F.test('bind inside a chunk lands in the session registry', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:define_start()
    session:define('scope_a', "bind('slot', Text('hi'))")
    session:define_end()

    local assembler = CompositionAssembler(session:contribution_snapshot())
    local assembled = assembler:assemble(Column({ children = { empty_slot('slot') } }))
    local owner = mount(assembled)
    F.eq(owner.root:children()[1].paragraph.text, 'hi', 'bound into the slot')
end)

F.test('define bind entries belong to their declaring scopes', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:define_start()
    session:define('scope_a', "bind('a', Text('a'))")
    session:define('scope_b', "bind('b', Text('b'))")

    local entries_a = session.contributions:entries_for_scope('scope_a')
    local entries_b = session.contributions:entries_for_scope('scope_b')
    F.eq(#entries_a, 1, 'scope a entry')
    F.eq(#entries_b, 1, 'scope b entry')
    F.eq(entries_a[1].scope_id, 'scope_a', 'scope a recorded')
    F.eq(entries_b[1].scope_id, 'scope_b', 'scope b recorded')
end)

F.test('removing one define scope leaves another scope bindable', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:define_start()
    session:define('scope_a', "bind('a', Text('a'))")
    session:define('scope_b', "bind('b', Text('b'))")
    session.contributions:remove_scope('scope_a')

    local assembled = CompositionAssembler(session:contribution_snapshot()):assemble(Column({
            children = { empty_slot('a'), empty_slot('b') }
        }))
    local owner = mount(assembled)
    F.eq(#owner.root:children(), 1, 'only scope b rendered')
    F.eq(owner.root:children()[1].paragraph.text, 'b', 'scope b remains')
end)

F.test('a scope accepts only its first define payload', function ()
    local warnings = 0
    local session = DefineSession({ builtins = { Text = Text } })
    session.on_error = function ()
        warnings = warnings + 1
    end
    session:define_start()
    session:define('scope_once', "first = 'accepted'")
    session:define('scope_once', "first = 'rejected'")
    session:define_end()
    F.eq(warnings, 1, 'duplicate scope warning')
    F.eq(session:env_for('scope_once').first, 'accepted', 'first payload retained')
end)

F.section('define: declarations and initialization order')

F.test('declarations validate before reserving a scope and normalize equivalent retries', function ()
    local session = DefineSession()
    session.modules:protect('host')
    for _, invalid in ipairs({
        { provides = { modules = { 'host.child' } } },
        { provides = { slots = { 'ext.bad' } } },
        { provides = { slots = { x = -1 } } },
        { provides = {} },
        { provides = { modules = { 'x', 'x' } } },
        { provides = { modules = { x = 1.5 } } },
        { provides = { extra = {} } },
        { requires = { 'ext.me.x' } },
        { requires = { ['ext.other.x'] = 0 } },
        { requires = { 'other.x' } },
        { optional = { 'ext.peer.x' }, requires = { 'ext.peer.x' } },
        { optional = { ['ext.peer.x'] = '1' } }
    }) do
        F.ok(not session:register('me', 'ran = true', invalid), 'invalid declaration rejected')
    end
    local manifest = { provides = { modules = { 'x' }, slots = { 'tools' } } }
    F.ok(session:register('me', 'no_export = true', manifest), 'valid declaration accepted')
    manifest.provides.modules[1] = 'changed'
    F.ok(not session:register('me', 'x = 1', manifest), 'input copied, changed retry rejected')
    F.ok(session:register('me', "mod('x', {v = 1})", {
            provides = { slots = { tools = 1 }, modules = { x = 1 } }
        }), 'array and explicit major one agree')
    session:finish_registration(function () end)
    F.ok(session:available('ext.me.x'), 'missing promised export retried')
    F.eq(session:env_for('me').no_export, nil, 'old environment gone')
    F.eq(session:declared('me').provides.slots.tools, 1, 'default slot major')
end)

F.test('required modules initialize by batch but binding sequence follows registration', function ()
    local order = {}
    local session = DefineSession({ builtins = { order = order, Text = Text, pcall = pcall } })
    session:register(
        'a',
        [[
        order[#order + 1] = 'a'
        local helper = require('ext.b.helper')
        bind('slot', helper.make())
        bind('slot', Text('another'))
        private = pcall(require, 'ext.b.private')
    ]], { requires = { ['ext.b.helper'] = 2 } }
    )
    session:register(
        'b',
        [[
        order[#order + 1] = 'b'
        declared('a').requires['ext.b.helper'] = 4
        mod('helper', { make = function () return Text('from b') end })
        mod('private', {})
        bind('slot', Text('b'))
    ]], { provides = { modules = { helper = 2 } } }
    )
    session:register(
        'c', [[
        order[#order + 1] = 'c'
        observed = declared('a').requires['ext.b.helper']
    ]]
    )
    session:finish_registration(function () end)
    F.eq(table.concat(order), 'bca', 'same batch in registration order before dependent')
    F.eq(session:env_for('c').observed, 2, 'declaration snapshots isolated')
    F.eq(session:env_for('a').private, false, 'undeclared global access denied')
    local entries = session:contribution_snapshot()
    F.eq(#entries, 3, 'committed contributions')
    for index, scope in ipairs({ 'a', 'a', 'b' }) do
        F.eq(entries[index].scope_id, scope, 'original registration order')
        F.eq(entries[index].sequence, index, 'sequence restored')
    end
    F.eq(entries[2].scope_sequence, 2, 'local order preserved')
    F.eq(session:declared('missing'), nil, 'missing declaration')
    F.ok(not session:available('ext.b.private'), 'private module not advertised')
end)

F.test('required failures stop only their dependents and distinguish cycles from blocked paths', function ()
    local runs = {}
    local session = DefineSession({ builtins = { runs = runs } })
    local function add(scope, provider, version)
        local required = provider and { ['ext.' .. provider .. '.api'] = version or 1 } or {}
        F.ok(session:register(scope, "runs[#runs + 1] = '" .. scope .. "'; mod('api', {})", {
                provides = { modules = { 'api' } },
                requires = required
            }), 'registered ' .. scope)
    end
    add('downstream', 'a')
    add('a', 'b')
    add('b', 'a')
    add('bad', 'free', 2)
    add('absent', 'missing')
    add('free')
    add('later', 'free')
    add('last', 'later')
    local results = {}
    session:finish_registration(function (scope, ok)
        results[scope] = ok
    end)
    F.eq(table.concat(runs, ','), 'free,later,last', 'only independent chain executed')
    F.eq(results.downstream, false, 'blocked scope completed as failed')
    F.ok(assert(session:failure_reason('a')):find('required cycle members: a, b', 1, true), 'cycle members identified')
    F.eq(session:failure_reason('b'), session:failure_reason('a'), 'both members reported')
    F.ok(assert(session:failure_reason('downstream')):find('blocked by a'), 'blocked path outside cycle')
    F.ok(assert(session:failure_reason('bad')):find('version mismatch'), 'incompatible major')
    F.ok(assert(session:failure_reason('absent')):find('ext.missing.api', 1, true), 'missing capability identified')
end)

F.test('overlapping required cycles mark every cycle member and only block downstream scopes', function ()
    local runs = {}
    local session = DefineSession({ builtins = { runs = runs } })
    local function add(scope, requires)
        session:register(scope, "runs[#runs + 1] = '" .. scope .. "'; mod('api', {})", {
            provides = { modules = { 'api' } },
            requires = requires
        })
    end
    add('downstream', { ['ext.b.api'] = 1 })
    add('a', { ['ext.b.api'] = 1, ['ext.c.api'] = 1 })
    add('b', { ['ext.a.api'] = 1 })
    add('c', { ['ext.a.api'] = 1 })
    add('independent', {})
    session:finish_registration(function () end)
    F.eq(table.concat(runs, ','), 'independent', 'only independent scope initializes')
    for _, scope in ipairs({ 'a', 'b', 'c' }) do
        F.ok(
            assert(session:failure_reason(scope)):find('required cycle members: a, b, c', 1, true),
            'overlapping cycle member identified: ' .. scope
        )
    end
    F.ok(
        assert(session:failure_reason('downstream')):find('blocked by b', 1, true),
        'downstream scope is blocked rather than marked cyclic'
    )
end)

F.test('major versions stay within the exact positive integer range', function ()
    local dependencies = require('define.src.dependencies')
    F.ok(dependencies.valid_major(9007199254740991), 'largest safe integer accepted')
    F.ok(not dependencies.valid_major(9007199254740992), 'first unsafe integer rejected')
    F.ok(not dependencies.valid_major(9007199254740993), 'rounded unsafe integer rejected')
end)

F.test('optional peers are visible only after initialization and lookup never invokes a loader', function ()
    local session = DefineSession({ builtins = { pcall = pcall } })
    local calls = 0
    local early, reason = session:available('ext.a.x')
    F.ok(not early and reason == 'initialization incomplete', 'premature lookup distinguished')
    session:register('a', "mod('x', { v = 1 })", {
        provides = { modules = { 'x' } },
        optional = { ['ext.b.x'] = 1, ['ext.b.other'] = 3, ['ext.c.x'] = 1, ['ext.missing.x'] = 1 }
    })
    session:register(
        'b', [[
        premature = pcall(import, 'ext.a.x')
        mod('x', { v = 2 })
        mod('other', {})
    ]], { provides = { modules = { 'x', 'other' } }, optional = { 'ext.a.x' } }
    )
    session:register('c', 'missing()', { provides = { modules = { 'x' } } })
    session:finish_registration(function () end)
    F.eq(session:env_for('b').premature, false, 'optional imports denied even when already committed')
    F.eq(session:try_import('a', 'ext.b.x').v, 2, 'first consumer sees later peer')
    F.eq(session:try_import('b', 'ext.a.x').v, 1, 'second consumer sees earlier peer')
    for name, expected in pairs({
        ['ext.b.other'] = 'version mismatch',
        ['ext.c.x'] = 'initialization failed',
        ['ext.missing.x'] = 'missing module'
    }) do
        local value, failure = session:try_import('a', name)
        F.ok(value == nil and failure and failure:find(expected), 'unavailable ' .. name)
    end
    -- Inject a fault behind the registry boundary; host loaders cannot own ext.*.
    session.modules.loaders['ext.a.x'] = function ()
        calls = calls + 1
        error('loader fault')
    end
    F.ok(session:available('ext.a.x'), 'metadata available')
    F.eq(calls, 0, 'metadata query is passive')
    F.raises(function () session:try_import('b', 'ext.a.x') end, 'loader fault', 'loader error not swallowed')
    F.eq(calls, 1, 'only actual import runs loader')
end)

F.test('reserved names reject host data and loaders without blocking the real provider', function ()
    local session = DefineSession()
    local registry = session.modules
    local id = 'ext.add.tools'
    F.raises(function () registry:add(id, {}) end, 'reserved extension', 'no host data')
    F.raises(function () registry:add_loader(id, function () end) end, 'reserved extension', 'no host loader')
    F.ok(not registry:has(id), 'rejection did not reserve the key')
    registry:protect('mp')
    for _, name in ipairs({ 'mp.', 'mp..good', 'mp.good' }) do
        F.ok(not session:register('add', 'x = 1', { provides = { modules = { name } } }), 'protected declaration')
        F.raises(function () registry:publish_scoped('add', name, {}) end, 'protected', 'protected publication')
    end
    local manifest = { provides = { modules = { 'tools', 'a.b' } } }
    session:register('add', "mod('tools', { value = 42 }); mod('a.b', {})", manifest)
    session:finish_registration(function () end)
    F.eq(registry:import_as(id, 'add').value, 42, 'real provider can publish')
    F.ok(registry:has('ext.add.a%2Eb'), 'ordinary dotted name remains valid')
end)

F.test('a failed payload contributes nothing and does not consume its scope', function ()
    local errors = 0
    local session = DefineSession({ builtins = { Text = Text } })
    session.on_error = function () errors = errors + 1 end
    session:define_start()
    session:define('scope_retry', "bind('title', Text('discarded'))\nmissing_call()")
    F.eq(#session.contributions:entries(), 0, 'failed payload is rolled back')
    session:define('scope_retry', "bind('title', Text('accepted'))")
    F.eq(#session.contributions:entries(), 1, 'scope can retry after failure')
    F.eq(errors, 1, 'failure is reported once')
end)

F.test('modules publish only after a payload succeeds', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session.on_error = function () end
    session:define_start()
    session:define('bad', "value = 1\nmod('delayed', { value = value })\nmissing_call()")
    F.ok(not session.modules:has('ext.bad.delayed'), 'failed module is not visible')
    session:define('good', "value = 2\nmod('published', { value = value })")
    F.ok(session.modules:has('ext.good.published'), 'successful module is published')
end)

F.section('define: deferred binding')

local function append_site(id, owner, excluded)
    return { spec = SlotSpec({ id = id, allow = { 'append' } }), owner = owner, excluded = excluded }
end

F.test('factories read later exports once, in mixed registration order, with isolated snapshots', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:register(
        'me',
        [[
        bind({ slot = 'bar', build = function () missing() end })
        bind('bar', require('later').make())
    ]]
    )
    session:register(
        'me',
        [[
        count = 0
        bind('bar', Text('before'))
        local spec = { slot = 'bar', extra = { label = 'saved' }, build = function (ctx)
            saved = ctx
            count = count + 1
            return ctx:try_import('later').make()
        end }
        bind(spec)
        spec.slot, spec.extra.label = 'elsewhere', 'changed'
        mod('later', { make = function () return Text('later') end })
        bind('bar', require('later').make())
    ]]
    )
    session:register('other', 'ok = true')
    session:finish_registration(function () end)
    local env = session:env_for('me')
    local entries = session:contribution_snapshot()
    F.eq(env.count, 0, 'factory did not execute during initialization')
    F.eq(#entries, 3, 'first attempt rolled back')
    F.eq(entries[2].opts.extra.label, 'saved', 'nested option snapshot')
    entries[2].targets[1].slot = 'mutated'
    local assembler = CompositionAssembler(session:contribution_snapshot(), { session = session })
    assembler:select_targets({ bar = append_site('bar') })
    F.eq(#assembler.contributions, 3, 'direct and deferred entries kept')
    F.eq(assembler.contributions[2].sequence, 2, 'sequence retained')
    F.eq(assembler.contributions[2].widget.text, 'later', 'read later local module')
    F.raises(function () env.saved:try_import('later') end, 'expired', 'context cannot escape')
    F.raises(function () assembler:select_targets({}) end, 'fresh', 'single selection pass')
    F.eq(env.count, 1, 'one factory call')
end)

F.test('location fallback and module compatibility are independent', function ()
    local tools = 'ext.subtitles.tools'
    for _, case in ipairs({
        { expected = tools, query = 'manager' },
        { exclude = 'unstable ancestor', expected = 'popup', query = 'manager' },
        { absent = true, expected = 'popup', query = 'local' },
        { api = 2, expected = tools, query = 'local' },
        { version = 2, expected = 'popup', query = 'manager' },
        { none = true }
    }) do
        local session = DefineSession({ builtins = { Text = Text } })
        session:register(
            'search',
            [[
            tool, row = 0, 0
            local function make(ctx)
                local api = ctx:try_import('ext.subtitles.search')
                click = api and api.execute or function () return 'local' end
                return Text(ctx.slot)
            end
            bind({ name = 'search', targets = {
                { slot = 'ext.subtitles.tools', build = function (ctx) tool = tool + 1; return make(ctx) end },
                { slot = 'popup', slot_version = 1, build = function (ctx) row = row + 1; return make(ctx) end }
            } })
        ]], { optional = { 'ext.subtitles.search' } }
        )
        if not case.absent then
            session:register('subtitles', "mod('search', { execute = function () return 'manager' end })", {
                provides = { modules = { search = case.api or 1 }, slots = { tools = case.version or 1 } }
            })
        end
        session:finish_registration(function () end)
        local assembler = CompositionAssembler(session:contribution_snapshot(), { session = session })
        local sites = { [tools] = append_site(tools, 'subtitles', case.exclude), popup = append_site('popup') }
        assembler:select_targets(case.none and {} or sites)
        local env = session:env_for('search')
        F.eq(env.tool, case.expected == tools and 1 or 0, 'tool count')
        F.eq(env.row, case.expected == 'popup' and 1 or 0, 'popup count')
        F.eq(#assembler.contributions, case.none and 0 or 1, 'unique entry')
        if case.expected then
            F.eq(assembler.contributions[1].slot_id, case.expected, 'selected location')
            F.eq(env.click(), case.query, 'action uses compatible API')
        end
        if case.expected ~= tools then
            F.eq(assembler.diagnostics[1].name, 'search', 'diagnostic names contribution')
            F.eq(assembler.diagnostics[1].slot_id, tools, 'excluded target')
        end
    end
end)

F.test('malformed bindings reject registration and selected failures never retry another location', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:define_start()
    for _, expr in ipairs({
        '{ targets = {} }',
        '{ slot = "a", targets = { t } }',
        '{ targets = { t, t } }',
        '{ slot = "a", build = false }',
        '{ targets = { [2] = t } }',
        't, Text("bad")',
        '{ targets = { t }, op = "set" }',
        '{ targets = { t }, priority = 0/0 }',
        '{ targets = { t }, priority = 1/0 }',
        '{ slot = "a", build = f, slot_version = 0 }',
        '{ targets = { { slot = "b", build = f, slot_version = 1.2 } } }'
    }) do
        F.raises(function ()
            session:define('bad', 'local function f() end; local t = { slot = "a", build = f }; bind(' .. expr .. ')')
        end, 'bind', expr)
    end
    local env = session:define(
        'bad',
        [[
        calls = 0
        local function add(slot, build)
            bind({ targets = { { slot = slot, build = build },
                { slot = 'backup', build = function () calls = calls + 1; return Text('unexpected') end } } })
        end
        add('a', function (ctx) failed = ctx; missing() end)
        add('a', function () return {} end)
        add('a', function () return nil end)
        add('closed', function () calls = calls + 1 end)
        bind('backup', Text('survivor'))
    ]]
    )
    session:define_end()
    local assembler = CompositionAssembler(session:contribution_snapshot(), { session = session })
    assembler:select_targets({
        a = append_site('a'),
        backup = append_site('backup'),
        closed = { spec = SlotSpec({ id = 'closed', default_op = 'set' }) }
    })
    F.eq(env.calls, 0, 'no second factory or forbidden call')
    F.eq(#assembler.contributions, 1, 'direct contribution survives')
    F.eq(#assembler.diagnostics, 4, 'all failures diagnosed')
    F.raises(function () env.failed:try_import('a') end, 'expired', 'context expires after error')
end)

F.test('the bind builtin rejects contributions after seal', function ()
    local session = DefineSession({ builtins = { Text = Text } })
    session:define_start()
    session:define_end()
    F.raises(function ()
        session:env_for('s').bind('late', Text('late'))
    end, 'RuntimeError', 'sealed bind')
end)
