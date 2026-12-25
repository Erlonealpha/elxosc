-- Initialization-only Slot contributions and immutable assembly.
---@namespace test.bind
---@using elxosc
---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require('framework')
local std = require('elxlibs.std')

local text_layout = require('src.text.text_layout')
local constraints_mod = require('src.layout.constraints')
local render_owner = require('src.render.render_owner')
local widget_mod = require('src.widgets.framework')
local binding_mod = require('src.widgets.binding')
local layout_widgets = require('widgets')
local basic_widgets = require('material')
local slot_mod = require('define.src.slot')

local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local StatelessWidget = widget_mod.StatelessWidget
local InheritedWidget = widget_mod.InheritedWidget
local Column = layout_widgets.Column
local SizedBox = layout_widgets.SizedBox
local Text = basic_widgets.Text
local SlotSpec = slot_mod.SlotSpec
local SlotWrap = slot_mod.SlotWrap
local ContributionRegistry = slot_mod.ContributionRegistry
local CompositionAssembler = slot_mod.CompositionAssembler

---@class FixedLayout: TextLayout
---@overload fun(): self
local FixedLayout = std.class.new('FixedLayout', text_layout.TextLayout)
function FixedLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(FixedLayout())

local function mount(widget)
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(widget, owner)
    owner:set_viewport(Constraints.loose(1000, 1000))
    owner:layout()
    return owner, binding
end

local function assemble(root, registry)
    local assembler = CompositionAssembler(registry and registry:seal() or {})
    return assembler:assemble(root)
end

-- == inherited widgets ======================================================

F.section('bind: inherited widgets')

---@class _ThemeOptions
---@field key?   any
---@field child? Widget

---@class Theme: InheritedWidget
---@field value string
---@overload fun(value: string, options: _ThemeOptions?): self
local Theme = std.class.new(
    'Theme', --[[@as 'test.bind.Theme']]
    InheritedWidget
)
function Theme:__init(value, options)
    options = options or {}
    self.key = options.key
    self.value = value
    self.child = options.child
end

---@class Show: StatelessWidget
---@overload fun(key: any?): self
local Show = std.class.new('Show', StatelessWidget)
function Show:build(context)
    local theme = context:depend_on_inherited(Theme)
    return Text(theme and theme.value or 'none')
end

F.test('descendants read the value without prop drilling', function ()
    local owner = mount(Theme('dark', { child = Column({ children = { Show() } }) }))
    F.eq(owner.root:children()[1].paragraph.text, 'dark', 'read from the ancestor')
end)

F.test('the lookup returns nothing when no provider is above', function ()
    local owner = mount(Column({ children = { Show() } }))
    F.eq(owner.root:children()[1].paragraph.text, 'none', 'no provider')
end)

F.test('replacing the provider updates dependents', function ()
    local owner, binding = mount(Theme('dark', { child = Column({ children = { Show() } }) }))
    binding:set_root_widget(Theme('light', { child = Column({ children = { Show() } }) }))
    owner:layout()
    F.eq(owner.root:children()[1].paragraph.text, 'light', 'rebuilt with the new value')
end)

-- == Slot protocol ==========================================================

F.section('bind: Slot contributions')

F.test('set replaces the Slot value without mutating the input description', function ()
    local default = Text('default')
    local spec = SlotSpec({ id = 'title', allow = { 'set' }, default_op = 'set' })
    local root = SlotWrap(spec, default)
    local registry = ContributionRegistry()
    local options = { op = 'set', marker = 'caller' }
    registry:add('title', Text('bound'), options, 'scope_a')
    local assembled = assemble(root, registry)
    local owner = mount(assembled)

    F.eq(owner.root.paragraph.text, 'bound', 'set value is mounted')
    F.eq(root.default_value, default, 'caller-owned default remains unchanged')
    F.eq(options.op, 'set', 'caller-owned options remain unchanged')
end)

F.test('set keeps the first valid contribution and diagnoses later values', function ()
    local spec = SlotSpec({ id = 'title', allow = { 'set' }, default_op = 'set' })
    local registry = ContributionRegistry()
    registry:add('title', Text('first'), { op = 'set' }, 'a')
    registry:add('title', Text('second'), { op = 'set' }, 'b')
    local assembler = CompositionAssembler(registry:seal())
    local assembled = assembler:assemble(SlotWrap(spec, Text('default')))
    local owner = mount(assembled)

    F.eq(owner.root.paragraph.text, 'first', 'first set wins')
    F.eq(#assembler.diagnostics, 1, 'later set is diagnosed')
end)

F.test('replace is repeatable and the last valid replacement wins', function ()
    local spec = SlotSpec({ id = 'app', allow = { 'replace' }, default_op = 'replace' })
    local registry = ContributionRegistry()
    registry:add('app', Text('first'), { op = 'replace' }, 'a')
    registry:add('app', Text('last'), { op = 'replace' }, 'b')
    local assembled = assemble(SlotWrap(spec, Text('default')), registry)
    local owner = mount(assembled)
    F.eq(owner.root.paragraph.text, 'last', 'last replacement wins')
end)

F.test('append uses SlotSpec ordering and generated identities', function ()
    local spec = SlotSpec({
        id = 'actions',
        allow = { 'append' },
        default_op = 'append',
        default_value = { Text('default') },
        builder = function (value)
            local children = value
            ---@cast children Widget[]
            return Column({ children = children })
        end
    })
    local registry = ContributionRegistry()
    registry:add('actions', Text('last'), { op = 'append', name = 'last', priority = 1 }, 'a')
    registry:add('actions', Text('first'), { op = 'append', name = 'first', pos = 'first', priority = 2 }, 'b')
    local assembled = assemble(SlotWrap(spec), registry)
    local owner = mount(assembled)
    local children = owner.root:children()
    F.eq(children[1].paragraph.text, 'first', 'first position is honored')
    F.eq(children[2].paragraph.text, 'default', 'default content is retained')
    F.eq(children[3].paragraph.text, 'last', 'append content is present')
end)

F.test('deep contributions resolve after a shallow replacement', function ()
    local title_spec = SlotSpec({ id = 'title', allow = { 'set' }, default_op = 'set' })
    local app_spec = SlotSpec({ id = 'app', allow = { 'replace' }, default_op = 'replace' })
    local custom_app = Column({ children = { SlotWrap(title_spec, Text('custom default')) } })
    local registry = ContributionRegistry()
    registry:add('title', Text('deep'), { op = 'set' }, 'deep')
    registry:add('app', custom_app, { op = 'replace' }, 'shallow')
    local assembled = assemble(SlotWrap(app_spec, Text('default app')), registry)
    local owner = mount(assembled)
    F.eq(owner.root:children()[1].paragraph.text, 'deep', 'deep bind reaches replacement tree')
end)

F.test('unknown and invalid contributions are ignored with diagnostics', function ()
    local spec = SlotSpec({ id = 'known', allow = { 'set' }, default_op = 'set' })
    local registry = ContributionRegistry()
    registry:add('known', Text('bad'), { op = 'append' }, 'bad-op')
    registry:add('unknown', Text('lost'), { op = 'set' }, 'unknown')
    local assembler = CompositionAssembler(registry:seal())
    local assembled = assembler:assemble(SlotWrap(spec, Text('default')))
    local owner = mount(assembled)
    F.eq(owner.root.paragraph.text, 'default', 'invalid values do not replace defaults')
    F.eq(#assembler.diagnostics, 2, 'both failures are diagnosed')
end)

F.test('false operation is rejected and does not reserve the first valid contribution', function ()
    local registry = ContributionRegistry()
    F.raises(function ()
        registry:add('title', Text('invalid'), ({ op = false } --[[@as any]]), 'scope')
    end, "unknown Slot operation 'false'", 'false is not the same as an omitted operation')
    registry:add('title', Text('valid'), { op = 'set' }, 'scope')
    local result = assemble(SlotWrap(SlotSpec({ id = 'title', allow = { 'set' }, default_op = 'set' })), registry)
    F.eq(result.text, 'valid', 'valid contribution remains eligible')
end)

F.test('sealed contributions reject new bind calls', function ()
    local registry = ContributionRegistry()
    registry:add('title', Text('one'), nil, 'scope')
    registry:seal()
    F.raises(function ()
        registry:add('title', Text('two'), nil, 'scope')
    end, 'RuntimeError', 'sealed registry')
end)

F.test('assembly preserves direct and dict data without calling constructors again', function ()
    for _, dict in ipairs({ false, true }) do
        local initialized = 0
        ---@class SnapshotWidget: StatelessWidget
        ---@field child    Widget?
        ---@field scale    number
        ---@field enabled  boolean
        ---@field config   { nested: { timeout: number } }
        ---@field on_click fun()
        ---@overload fun(options: table): self
        local SnapshotWidget = std.class.new('SnapshotWidget', StatelessWidget, nil, { dict = dict })
        function SnapshotWidget:__init(options)
            initialized = initialized + 1
            assert(options ~= nil, 'required construction options')
            self.child = options.child
            self.scale = options.scale
            self.enabled = options.enabled
            self.config = options.config
            self.on_click = options.on_click
        end
        function SnapshotWidget:child_widgets()
            return self.child and { self.child } or {}
        end
        local original_child = SlotWrap(SlotSpec({ id = 'body', allow = { 'set' } }), Text('default'))
        local callback = function () end
        local source = SnapshotWidget({
            child = original_child,
            scale = 2.25,
            enabled = false,
            config = { nested = { timeout = 0 } },
            on_click = callback
        })
        local registry = ContributionRegistry()
        registry:add('body', Text('replacement'), nil, 'scope')
        local result = assemble(source, registry)

        F.eq(initialized, 1, 'assembly does not rerun required constructor or its side effects')
        F.ok(not rawequal(result, source), 'assembled description remains fresh')
        F.eq(result.__class, source.__class, 'class identity retained')
        F.eq(result.scale, 2.25, 'explicit scale retained')
        F.eq(result.enabled, false, 'false retained')
        F.eq(result.config.nested.timeout, 0, 'zero retained')
        F.eq(result.on_click, callback, 'callback identity retained')
        F.eq(result.child.text, 'replacement', 'child replacement reaches both storage modes')
        F.eq(source.child, original_child, 'source child is not modified')
        result.config.nested.timeout = 9
        F.eq(source.config.nested.timeout, 0, 'ordinary configuration tables remain isolated')
    end
end)

F.test('Slot options retain dataclass values inside independent surrounding tables', function ()
    local Size = require('src.foundation.geometry').Size
    local value = Size(3, 4)
    local opts = { nested = { size = value } }
    local registry = ContributionRegistry()
    registry:add('title', Text('one'), opts, 'scope')
    opts.nested.size = Size(8, 9)
    local saved = registry:snapshot()[1].opts
    F.ok(saved.nested ~= opts.nested, 'plain options copied')
    F.ok(rawequal(saved.nested.size, value), 'dataclass value identity retained')
    F.eq(saved.nested.size:area(), 12, 'methods preserved')
end)

F.test('empty and faulty extension Slots clear fields and compact lists without disturbing siblings', function ()
    local Button = require('player.src.extension_controls').PlayerControlButton
    for _, mode in ipairs({ 'empty', 'error', 'invalid' }) do
        local builds, clicks = 0, 0
        local function make(name, fallback)
            return SlotWrap(SlotSpec({
                    id = 'ext.owner.' .. name,
                    empty_widget = fallback,
                    builder = function ()
                        builds = builds + 1
                        if mode == 'error' then
                            error('broken')
                        elseif mode == 'invalid' then
                            return 'bad' --[[@as any]]
                        end
                    end
                }))
        end
        local registry = ContributionRegistry()
        local source = Column({
            children = {
                SizedBox({ child = make('optional') }),
                make('row'),
                Theme('required', { child = make('required', Text('empty')) }),
                Button({ icon = 'science', on_click = function () clicks = clicks + 1 end })
            }
        })
        registry:add('root', source, nil, 'owner')
        local result, diagnostics = assemble(SlotWrap(SlotSpec({ id = 'root', default_op = 'set' })), registry)
        F.eq(#result.children, 3, 'compact list')
        F.eq(result.children[1].child, nil, 'removed optional child')
        F.eq(result.children[2].child.text, 'empty', 'required substitute')
        result.children[3].on_click()
        result.children[3].on_click()
        F.eq(clicks, 2, 'independent sibling and repeat action')
        F.eq(builds, 3, 'only once per slot')
        F.eq(#source.children, 4, 'immutable description')
        F.eq(#diagnostics, mode == 'empty' and 0 or 3, 'only faults reported')
        for _, diagnostic in ipairs(diagnostics) do
            F.eq(diagnostic.scope_id, 'owner', 'source scope')
            F.ok(assert(diagnostic.path):find(diagnostic.slot_id, 1, true), 'diagnostic path')
        end
    end
end)

F.test('illegal children returned by an extension are removed without aborting the root', function ()
    local clicks, runs = 0, 0
    local broken = SlotWrap(SlotSpec({
            id = 'ext.owner.inner',
            allow = { 'set' },
            default_op = 'set',
            builder = function ()
                runs = runs + 1
                return Column({
                    children = {
                        'bad' --[[@as any]]
                    }
                })
            end,
            empty_widget = Text('fallback')
        }))
    local source = Column({
        children = {
            'bad', --[[@as any]]
            broken,
            require('player.src.extension_controls').PlayerControlButton({
                icon = 'science',
                on_click = function () clicks = clicks + 1 end
            })
        }
    })
    local registry = ContributionRegistry()
    registry:add('root', source, { op = 'set' }, 'owner')
    registry:add('ext.owner.inner', Text('trigger'), { op = 'set' }, 'owner')
    local assembler = CompositionAssembler(registry:seal())
    local result = assembler:assemble(SlotWrap(SlotSpec({ id = 'root', allow = { 'set' }, default_op = 'set' })))
    F.eq(#result.children, 2, 'illegal direct child removed and sibling kept')
    F.eq(#result.children[1].children, 0, 'illegal builder child removed locally')
    result.children[2].on_click()
    F.eq(clicks, 1, 'independent extension button remains interactive')
    F.eq(runs, 1, 'builder executes once')
    F.eq(#assembler.diagnostics, 2, 'both invalid child paths diagnosed')
    for _, diagnostic in ipairs(assembler.diagnostics) do
        F.eq(diagnostic.scope_id, 'owner', 'extension attribution')
        local path = assert(diagnostic.path)
        F.ok(path:find('1', 1, true) or path:find('2', 1, true), 'child path included')
    end
end)

F.test('grouped and plain builders use identical positions, isolated options and qualified names', function ()
    local registry = ContributionRegistry()
    local opts = { name = 'search', pos = { after = 'search' }, priority = 10, extra = { value = { n = 2 } } }
    registry:add('tools', Text('one'), opts, 'user')
    registry:add('tools', Text('two'), { name = 'search', pos = { after = 'search' } }, 'other')
    registry:add('tools', Text('three'), { name = 'next', pos = { before = 'ext.user.search' } }, 'other')
    registry:add('tools', Text('end'), { group = 'end', name = 'end' }, 'other')
    F.raises(
        function () registry:add('elsewhere', Text('x'), { name = 'search' }, 'user') end, 'duplicate contribution',
        'names are unique across slots'
    )
    local function add(name, group, target)
        registry:add('tools', Text(name), { name = name, group = group, pos = target and { after = target } }, 'x')
    end
    add('unknown', 'missing')
    add('cross', 'end', 'search')
    add('missing', nil, 'ext.absent.search')
    add('a', nil, 'ext.x.b')
    add('b', nil, 'ext.x.a')
    add('limit', 'end')
    registry:add('tools', Text('anonymous'), {}, 'x')
    local function build(entries)
        local options = {
            id = 'tools',
            default_op = 'append',
            groups = { 'main', 'end' },
            require_name = true,
            anchors = { 'search' },
            append_limit = 5,
            normalize_options = function (extra)
                if extra.value then extra.value.n = extra.value.n + 1 end
                return extra
            end
        }
        if entries then
            options.entry_builder = function (items)
                local entry = items[4]
                F.eq(items.count, 5, 'limited after grouping')
                F.eq(items[1].id, 'search', 'built-in anchor')
                F.eq(entry.id, 'ext.user.search', 'user scope is not user space')
                F.eq(entry.scope_id, 'user', 'origin')
                F.eq(entry.name, 'search', 'local name')
                F.eq(entry.sequence, 1, 'original sequence')
                F.eq(entry.group, 'main', 'default group')
                F.eq(entry.priority, 10, 'priority')
                entry.opts.extra.value.n = 7
                F.eq(entry.opts.extra.value.n, 3, 'isolated nested option')
                F.raises(function () entry.name = 'bad' end, 'read-only', 'immutable entry')
                F.raises(function () items[1] = nil end, 'read-only', 'immutable order')
                local list = {}
                for i = 1, items.count do
                    list[i] = items[i].widget
                end
                return Column({ children = list })
            end
        else
            options.builder = function (items) return Column({ children = items }) end
        end
        local result, warnings = assemble(SlotWrap(SlotSpec(options), { Text('base') }), registry)
        F.eq(#warnings, 7, 'unknown and cross groups, missing anchor, cycle, limit, name')
        local names = {}
        for index, child in ipairs(result.children) do
            names[index] = child.text
        end
        F.eq(table.concat(names, ','), 'base,two,three,one,end', 'same-anchor insertion and stable relative positions')
    end
    build(false)
    build(true)
    F.eq(opts.extra.value.n, 2, 'caller options preserved')
    F.eq(registry:snapshot()[1].opts.extra.value.n, 2, 'sealed options preserved')
    for _, reserved in ipairs({ 'ext.a.b', 'user.search' }) do
        F.raises(function () SlotSpec({ id = 's', anchors = { reserved } }) end, 'reserved', 'reserved anchor')
    end
    F.raises(function () SlotSpec({ id = 's', groups = { 'a', [3] = 'b' } }) end, 'dense', 'no sparse groups')
end)
