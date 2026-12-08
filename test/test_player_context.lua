-- Provider and host-independent player context values/stores.
---@namespace test.player_context
---@using elxosc
---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused, call-non-callable

local F = require('framework')
local std = require('elxlibs.std')

local constraints_mod = require('src.layout.constraints')
local render_owner = require('src.render.render_owner')
local text_layout = require('src.text.text_layout')
local widget_mod = require('src.widgets.framework')
local binding_mod = require('src.widgets.binding')
local provider_mod = require('src.widgets.provider')
local player_context = require('player.src.context')

local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local StatelessWidget = widget_mod.StatelessWidget
local state_mod = require('src.widgets.state')
local Text = require('material').Text
local Provider = provider_mod.Provider
local PlayerSnapshot = player_context.PlayerSnapshot
local PlayerStore = player_context.PlayerStore
local PlayerProvider = player_context.PlayerProvider
local PlayerCapability = player_context.PlayerCapability
local PlayerScope = player_context.PlayerScope

---@class PlayerContextLayout: TextLayout
---@overload fun(): self
local FixedLayout = std.class.new('PlayerContextLayout', text_layout.TextLayout)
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

---@class PlayerContextReader: StatelessWidget
---@overload fun(key: any?): self
local Reader = std.class.new('PlayerContextReader', StatelessWidget)
function Reader:build(context)
    local provider = PlayerProvider.of(context)
    return Text('value=' .. tostring(provider.snapshot.value))
end

---@class PlayerContextMaybeReader: StatelessWidget
---@overload fun(key: any?): self
local MaybeReader = std.class.new('PlayerContextMaybeReader', StatelessWidget)
function MaybeReader:build(context)
    local provider = PlayerProvider.maybe_of(context)
    return Text(provider and 'provided' or 'missing')
end

F.section('player context: provider lookup')

F.test('the player aggregate preserves context class identity', function ()
    local api = require('player')
    F.ok(require('widgets').Provider == Provider, 'framework Provider identity')
    F.ok(api.PlayerSnapshot == PlayerSnapshot, 'PlayerSnapshot identity')
    F.ok(api.PlayerStore == PlayerStore, 'PlayerStore identity')
    F.ok(api.PlayerProvider == PlayerProvider, 'PlayerProvider identity')
    F.ok(api.PlayerScope == PlayerScope, 'PlayerScope identity')
end)

F.test('Provider of and maybe_of use the inherited dependency lookup', function ()
    local snapshot = PlayerSnapshot({ value = 1 })
    local owner, binding = mount(PlayerProvider({
            snapshot = snapshot,
            child = MaybeReader()
        }))
    local inherited = PlayerProvider.read(binding.root_element.child)
    F.eq(inherited.snapshot.value, snapshot.value, 'PlayerProvider.read returns the ancestor')
    F.eq(owner.root.paragraph.text, 'provided', 'maybe_of sees the ancestor')
end)

F.test('maybe_of returns nil outside a provider', function ()
    local owner, binding = mount(MaybeReader())
    F.ok(PlayerProvider.maybe_read(binding.root_element) == nil, 'missing provider is nil')
    F.eq(owner.root.paragraph.text, 'missing', 'descendant handles the missing provider')
end)

F.test('Provider.of can query a concrete inherited Provider class', function ()
    ---@class _MarkerProviderOptions
    ---@field key?   any
    ---@field child? Widget
    ---@field value? string

    ---@class MarkerProvider: Provider
    ---@field value? string
    ---@overload fun(options: _MarkerProviderOptions?): self
    local Marker = std.class.new('MarkerProvider', Provider)
    function Marker:__init(options)
        options = options or {}
        self.key = options.key
        self.child = options.child
        self.value = options.value
    end

    ---@class ShowMarker: StatelessWidget
    ---@overload fun(key: any?): self
    local ShowMarker = std.class.new('ShowMarker', StatelessWidget)
    function ShowMarker:build(context)
        local marker = Provider.of(
            context,
            Marker --[[@as std.class]]
        )
        return Text(marker.value)
    end

    local owner = mount(Marker({ value = 'marker', child = ShowMarker() }))
    F.eq(owner.root.paragraph.text, 'marker', 'concrete Provider lookup')
end)

F.test('Provider lookup uses exact runtime class identity', function ()
    ---@class _BaseProviderOptions
    ---@field key?   any
    ---@field child? Widget
    ---@field value? string

    ---@class BaseProvider: Provider
    ---@field value? string
    ---@overload fun(options: _BaseProviderOptions?): self
    local Base = std.class.new('BaseProvider', Provider)
    function Base:__init(options)
        options = options or {}
        self.key = options.key
        self.child = options.child
        self.value = options.value
    end
    ---@class ChildProvider: BaseProvider
    ---@overload fun(options: _BaseProviderOptions?): self
    local Child = std.class.new('ChildProvider', Base)

    ---@class ShowBaseProvider: StatelessWidget
    ---@overload fun(key: any?): self
    local ShowBase = std.class.new('ShowBaseProvider', StatelessWidget)
    function ShowBase:build(context)
        local provider = Provider.of(
            context,
            Base --[[@as std.class]]
        )
        return Text(provider.value)
    end

    local owner = mount(Base({
            value = 'base',
            child = Child({ value = 'child', child = ShowBase() })
        }))
    F.eq(owner.root.paragraph.text, 'base', 'base lookup skips the child Provider class')
end)

F.test('read does not register a dependency or rebuild on Provider update', function ()
    local builds = 0
    ---@class ReadProbe: StatelessWidget
    ---@overload fun(key: any?): self
    local ReadProbe = std.class.new('ReadProbe', StatelessWidget)
    function ReadProbe:build(context)
        builds = builds + 1
        local provider = PlayerProvider.read(context)
        return Text('read=' .. provider.snapshot.value)
    end

    local probe = ReadProbe()
    local owner, binding = mount(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 1 }),
            child = probe
        }))
    F.eq(builds, 1, 'read probe initially builds once')

    binding:set_root_widget(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 2 }),
            child = probe
        }))
    binding:flush_build()
    owner:layout()
    F.eq(builds, 1, 'read probe is not rebuilt by Provider updates')
    F.eq(owner.root.paragraph.text, 'read=1', 'non-listening value remains stable')
end)

F.test('update_should_notify false skips dependency callbacks', function ()
    ---@class _QuietProviderOptions
    ---@field key?   any
    ---@field child? Widget

    ---@class QuietProvider: Provider
    ---@overload fun(options: _QuietProviderOptions?): self
    local QuietProvider = std.class.new('QuietProvider', Provider)
    function QuietProvider:__init(options)
        options = options or {}
        self.key = options.key
        self.child = options.child
    end
    function QuietProvider:update_should_notify()
        return false
    end

    local dependency_calls = 0
    ---@class QuietState: State
    ---@overload fun(): self
    local QuietState = std.class.new('QuietState', state_mod.State)
    function QuietState:did_change_dependencies()
        dependency_calls = dependency_calls + 1
    end
    function QuietState:build()
        return Text('quiet')
    end
    ---@class QuietWidget: StatefulWidget
    ---@overload fun(key: any?): self
    local QuietWidget = std.class.new('QuietWidget', widget_mod.StatefulWidget)
    function QuietWidget:create_state()
        return QuietState()
    end

    local owner, binding = mount(QuietProvider({ child = QuietWidget() }))
    binding:set_root_widget(QuietProvider({ child = QuietWidget() }))
    binding:flush_build()
    owner:layout()
    F.eq(dependency_calls, 1, 'quiet Provider does not notify dependents')
end)

F.test('replacing a Provider notifies registered dependents', function ()
    local owner, binding = mount(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 1 }),
            child = Reader()
        }))
    binding:set_root_widget(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 2 }),
            child = Reader()
        }))
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, 'value=2', 'dependent rebuilt with the replacement')
end)

F.test('did_change_dependencies runs before the first build and on updates', function ()
    local dependency_calls = 0
    local build_calls = 0
    ---@class DependencyState: State
    ---@field latest number
    ---@overload fun(): self
    local DependencyState = std.class.new('DependencyState', state_mod.State)
    function DependencyState:did_change_dependencies()
        dependency_calls = dependency_calls + 1
        self.latest = PlayerProvider.snapshot_of(assert(self.context)).value
    end
    function DependencyState:build()
        build_calls = build_calls + 1
        return Text(string.format('dependency=%d', self.latest))
    end

    ---@class DependencyWidget: StatefulWidget
    ---@overload fun(key: any?): self
    local DependencyWidget = std.class.new('DependencyWidget', widget_mod.StatefulWidget)
    function DependencyWidget:create_state()
        return DependencyState()
    end

    local owner, binding = mount(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 1 }),
            child = DependencyWidget()
        }))
    F.ok(next(binding.root_element.dependents) ~= nil, 'state registers dependency')
    F.eq(dependency_calls, 1, 'initial dependency callback runs once')
    F.eq(build_calls, 1, 'initial build runs after dependency callback')
    F.eq(owner.root.paragraph.text, 'dependency=1', 'initial dependency value')

    binding:set_root_widget(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 2 }),
            child = DependencyWidget()
        }))
    binding:flush_build()
    owner:layout()
    F.ok(next(binding.root_element.dependents) ~= nil, 'dependency remains after update')
    F.eq(dependency_calls, 2, 'provider update invokes dependency callback')
    F.eq(build_calls, 2, 'provider update rebuilds once')
    F.eq(owner.root.paragraph.text, 'dependency=2', 'updated dependency value')
end)

F.test('listening lookup is rejected in init_state and dispose', function ()
    ---@class LookupInInitState: State
    ---@overload fun(): self
    local InitState = std.class.new('LookupInInitState', state_mod.State)
    function InitState:init_state()
        PlayerProvider.maybe_of(assert(self.context))
    end
    function InitState:build()
        return Text('init')
    end
    ---@class LookupInInitWidget: StatefulWidget
    ---@overload fun(key: any?): self
    local InitWidget = std.class.new('LookupInInitWidget', widget_mod.StatefulWidget)
    function InitWidget:create_state()
        return InitState()
    end

    F.raises(function ()
        mount(PlayerProvider({ snapshot = PlayerSnapshot(), child = InitWidget() }))
    end, 'RuntimeError', 'listening lookup in init_state')

    ---@class LookupInDisposeState: State
    ---@overload fun(): self
    local DisposeState = std.class.new('LookupInDisposeState', state_mod.State)
    function DisposeState:dispose()
        PlayerProvider.maybe_of(assert(self.context))
    end
    function DisposeState:build()
        return Text('dispose')
    end
    ---@class LookupInDisposeWidget: StatefulWidget
    ---@overload fun(key: any?): self
    local DisposeWidget = std.class.new('LookupInDisposeWidget', widget_mod.StatefulWidget)
    function DisposeWidget:create_state()
        return DisposeState()
    end

    local _, binding = mount(PlayerProvider({ snapshot = PlayerSnapshot(), child = DisposeWidget() }))
    F.raises(function ()
        binding:set_root_widget(Text('gone'))
    end, 'RuntimeError', 'listening lookup in dispose')
end)

F.section('player context: snapshots')

F.test('PlayerSnapshot copies caller fields and nested tables', function ()
    local fields = { value = 1, metadata = { enabled = true } }
    local snapshot = PlayerSnapshot(fields)
    fields.value = 2
    fields.metadata.enabled = false
    fields.added = true

    F.eq(snapshot.value, 1, 'scalar input is isolated')
    F.ok(snapshot.metadata.enabled, 'nested input is isolated')
    F.ok(snapshot.added == nil, 'later input fields are not visible')
end)

F.test('PlayerSnapshot copy applies independent overrides', function ()
    local snapshot = PlayerSnapshot({ value = 1, title = 'old' })
    local overrides = { value = 2 }
    local copy = snapshot:copy(overrides)
    overrides.value = 3

    F.eq(snapshot.value, 1, 'copy leaves the original unchanged')
    F.eq(copy.value, 2, 'copy applies the override')
    F.eq(copy.title, 'old', 'copy retains other fields')
    F.eq(copy:to_table().value, 2, 'to_table returns the copied value')
end)

F.test('Store consumers receive read-only snapshot views', function ()
    local store = PlayerStore({ value = 1, metadata = { enabled = true } })
    local snapshot = store:get()
    F.raises(function ()
        snapshot.value = 2
    end, 'RuntimeError', 'scalar snapshot field is read-only')
    F.raises(function ()
        snapshot.metadata.enabled = false
    end, 'RuntimeError', 'nested snapshot field is read-only')
    local copy = snapshot:to_table()
    copy.metadata.enabled = false
    F.ok(store:get().metadata.enabled, 'mutable copies do not alter the store')
end)

F.test('Snapshot copy isolates nested history and exports while preserving override aliases', function ()
    local shared = { nested = { value = 1 } }
    local original = PlayerSnapshot({ first = shared, second = shared })
    F.ok(rawequal(original.first, original.second), 'constructor preserves input aliases')
    local inherited = original:copy()
    F.ok(not rawequal(inherited.first, inherited.second), 'exported fields keep their existing separate copies')
    inherited.first.nested.value = 2
    F.eq(original.first.nested.value, 1, 'history has independent nested data')
    F.eq(inherited.second.nested.value, 1, 'separate exported fields are independent')
    local override = { nested = { value = 3 } }
    local next_snapshot = original:copy({ first = override, second = override })
    F.ok(rawequal(next_snapshot.first, next_snapshot.second), 'override aliases survive copying')
    override.nested.value = 4
    F.eq(next_snapshot.first.nested.value, 3, 'caller override stays isolated')
    local exported = next_snapshot:to_table()
    exported.first.nested.value = 5
    F.eq(next_snapshot.first.nested.value, 3, 'export remains independent')
    local view = next_snapshot:readonly():copy({ label = 'copied' })
    F.eq(view.first.nested.value, 3, 'readonly copy preserves data')
    F.raises(function ()
        view.first.nested.value = 6
    end, 'RuntimeError', 'readonly copy remains protected')
end)

F.test('Snapshot copy validates overrides and merged capabilities before publication', function ()
    local original = PlayerSnapshot({ capabilities = { test = { status = 'available' } } })
    local cyclic = {}
    cyclic.self = cyclic
    for _, fields in ipairs({
        { data = cyclic },
        { data = math.huge },
        { capabilities = { test = { status = 'invalid' } } },
        { _reserved = true }
    }) do
        F.raises(function ()
            original:copy(fields)
        end, 'ValueError', 'invalid override rejected')
    end
    F.eq(original:capability('test').status, 'available', 'failed copy leaves history intact')
    -- Raw snapshots retain the existing data-object API. The merged copy must
    -- validate retained capabilities even when there is no override for them.
    original.capabilities.test.status = 'invalid'
    F.raises(function ()
        original:copy({ label = 'next' })
    end, 'ValueError', 'merged retained capabilities are revalidated')
end)

F.test('PlayerSnapshot rejects invalid data at its boundary', function ()
    F.raises(function ()
        PlayerSnapshot(
            'not a table' --[[@as player._PlayerSnapshotOptions]]
        )
    end, 'TypeError', 'non-table snapshot')
    F.raises(function ()
        PlayerSnapshot({ value = math.huge })
    end, 'ValueError', 'non-finite snapshot value')
    local cyclic = {}
    cyclic.self = cyclic
    F.raises(function ()
        PlayerSnapshot({ data = cyclic })
    end, 'ValueError', 'cyclic snapshot value')
end)

F.test('PlayerSnapshot exposes explicit capability states', function ()
    local snapshot = PlayerSnapshot({
        capabilities = {
            thumbfast = { status = 'available' },
            sponsorblock = { status = 'loading', detail = 'waiting for script' },
            yt_dlp = { status = 'error', error = 'not installed' }
        }
    })
    F.eq(snapshot:capability('thumbfast').status, 'available', 'available capability')
    F.eq(snapshot:capability('sponsorblock').status, 'loading', 'loading capability')
    F.eq(snapshot:capability('yt_dlp').error, 'not installed', 'error capability')
    F.eq(
        snapshot:capability('missing').status, 'unavailable',
        'missing capability is explicitly unavailable to the caller'
    )
    F.raises(function ()
        PlayerSnapshot({ capabilities = { bad = { status = 'maybe' } } })
    end, 'status must be available', 'invalid capability status')
end)

F.section('player context: store')

F.test('PlayerStore notifies active subscribers in registration order', function ()
    local store = PlayerStore(PlayerSnapshot({ value = 0 }))
    local order = {}
    local first = store:subscribe(function (snapshot, previous)
        order[#order + 1] = 'first:' .. snapshot.value .. ':' .. previous.value
    end)
    local second = store:subscribe(function (snapshot)
        order[#order + 1] = 'second:' .. snapshot.value
    end)

    F.ok(store:get().value == 0, 'get returns the current snapshot')
    store:replace(PlayerSnapshot({ value = 1 }))
    F.eq(order[1], 'first:1:0', 'first listener runs first')
    F.eq(order[2], 'second:1', 'second listener runs second')

    F.ok(first:is_active() and second:is_active(), 'subscriptions start active')
end)

F.test('PlayerStore selector subscriptions ignore unrelated snapshot fields', function ()
    local store = PlayerStore({ value = 0, title = 'old' })
    local calls = {}
    local subscription = store:subscribe_selector(function (snapshot)
        return snapshot:get('value')
    end,
        function (selected, previous_selected, snapshot, previous)
            calls[#calls + 1] = {
                selected = selected,
                previous = previous_selected,
                current_title = snapshot:get('title'),
                previous_title = previous:get('title')
            }
        end)

    store:replace({ value = 0, title = 'new' })
    F.eq(#calls, 0, 'unrelated field does not notify selector')
    store:replace({ value = 1, title = 'newer' })
    F.eq(#calls, 1, 'selected field notifies selector')
    F.eq(calls[1].selected, 1, 'selected value')
    F.eq(calls[1].previous, 0, 'previous selected value')
    F.eq(calls[1].current_title, 'newer', 'current snapshot reaches selector')
    F.eq(calls[1].previous_title, 'new', 'previous snapshot reaches selector')
    F.ok(subscription:dispose(), 'selector subscription disposes')
end)

F.test('PlayerStore selector subscriptions compare nested readonly data', function ()
    local store = PlayerStore({ metadata = { title = 'A', artist = 'B' } })
    local calls = 0
    store:subscribe_selector(function (snapshot)
        return snapshot:get('metadata')
    end,
        function ()
            calls = calls + 1
        end)
    store:replace({ metadata = { title = 'A', artist = 'B' }, value = 1 })
    F.eq(calls, 0, 'structurally equal nested selection is stable')
    store:replace({ metadata = { title = 'C', artist = 'B' }, value = 1 })
    F.eq(calls, 1, 'nested selection changes once')
end)

F.test('PlayerCapability presents explicit capability failure states to a Widget', function ()
    local store = PlayerStore({
        capabilities = {
            thumbfast = { status = 'loading', detail = 'starting' }
        }
    })
    local owner, binding = mount(PlayerScope({
            store = store,
            child = PlayerCapability({
                name = 'thumbfast',
                builder = function (info)
                    return Text(info.status .. ':' .. (info.error or info.detail or ''))
                end
            })
        }))
    F.eq(owner.root.paragraph.text, 'loading:starting', 'loading state reaches the consumer')
    store:replace({
        capabilities = {
            thumbfast = { status = 'error', error = 'not installed' }
        }
    })
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, 'error:not installed', 'error state reaches the consumer')
end)

F.test('PlayerStore rejects invalid non-nil initial values', function ()
    F.raises(function ()
        PlayerStore(
            false --[[@as player.PlayerSnapshot]]
        )
    end, 'TypeError', 'boolean initial snapshot')
    F.raises(function ()
        PlayerStore(
            0 --[[@as player.PlayerSnapshot]]
        )
    end, 'TypeError', 'number initial snapshot')
end)

F.test('disposed subscriptions are idempotent and are not notified', function ()
    local store = PlayerStore({ value = 0 })
    local calls = 0
    local subscription = store:subscribe(function ()
        calls = calls + 1
    end)
    F.ok(subscription:dispose(), 'first dispose reports disposal')
    F.ok(not subscription:dispose(), 'second dispose is a no-op')
    store:replace({ value = 1 })
    F.eq(calls, 0, 'disposed listener is skipped')
    F.ok(not subscription:is_active(), 'subscription stays inactive')
end)

F.test('disposed subscriptions are removed from the Store', function ()
    local store = PlayerStore()
    for _ = 1, 20 do
        store:subscribe(function () end):dispose()
    end
    F.eq(#store._subscriptions, 0, 'disposed subscriptions do not accumulate')
end)

F.test('subscriber errors do not prevent later subscribers', function ()
    local errors = 0
    local calls = 0
    local store = PlayerStore({ value = 0 }, {
        on_error = function () errors = errors + 1 end
    })
    store:subscribe(function ()
        error('listener failed')
    end)
    store:subscribe(function ()
        calls = calls + 1
    end)
    store:replace({ value = 1 })
    F.eq(errors, 1, 'subscriber error is reported')
    F.eq(calls, 1, 'later subscribers still receive the update')
end)

F.test('Store compaction preserves disposal and new subscriber order during notification', function ()
    local events = {}
    local store = PlayerStore({ value = 0 }, {
        on_error = function ()
            events[#events + 1] = 'error'
        end
    })
    local next_subscription
    local last_subscription
    local first = store:subscribe(function (snapshot)
        events[#events + 1] = 'first:' .. snapshot.value
        if snapshot.value == 1 then
            next_subscription:dispose()
            last_subscription = store:subscribe(function (current)
                events[#events + 1] = 'added:' .. current.value
            end)
        end
    end)
    next_subscription = store:subscribe(function ()
        events[#events + 1] = 'disposed'
    end)
    local failing = store:subscribe(function (snapshot)
        events[#events + 1] = 'failing:' .. snapshot.value
        error('expected notification failure')
    end)
    local tail = store:subscribe(function (snapshot)
        events[#events + 1] = 'tail:' .. snapshot.value
    end)
    store:replace({ value = 1 })
    F.eq(table.concat(events, ','), 'first:1,failing:1,tail:1,error', 'new listener waits and disposed listener skips')
    events = {}
    store:replace({ value = 2 })
    F.eq(table.concat(events, ','), 'first:2,failing:2,tail:2,added:2,error', 'registration order after compaction')
    first:dispose()
    failing:dispose()
    tail:dispose()
    last_subscription:dispose()
    F.eq(#store._subscriptions, 0, 'no stale tail references')
    F.ok(next_subscription:dispose() == false, 'disposed handle stays idempotent')
end)

F.test('Store nested replacement retains snapshot arguments and registration order without mutations', function ()
    local store = PlayerStore({ value = 0 })
    local events = {}
    local first = store:subscribe(function (snapshot, previous)
        events[#events + 1] = 'first:' .. snapshot.value .. ':' .. previous.value
        if snapshot.value == 1 then
            store:replace({ value = 2 })
        end
    end)
    local second = store:subscribe(function (snapshot, previous)
        events[#events + 1] = 'second:' .. snapshot.value .. ':' .. previous.value
    end)
    store:replace({ value = 1 })
    F.eq(
        table.concat(events, ','), 'first:1:0,first:2:1,second:2:1,second:1:0',
        'nested and outer arguments remain distinct'
    )
    F.eq(store:get().value, 2, 'latest nested replacement is current')
    first:dispose()
    second:dispose()
    F.eq(#store._subscriptions, 0, 'nested notifications release all handles')
end)

F.section('player context: scope lifecycle')

F.test('PlayerScope connects Store updates to State and descendants', function ()
    local store = PlayerStore({ value = 1 })
    local owner, binding = mount(PlayerScope({
            store = store,
            child = Reader()
        }))
    local state = binding.root_element.state
    F.eq(owner.root.paragraph.text, 'value=1', 'scope exposes its initial snapshot')

    store:replace({ value = 2 })
    F.ok(binding.build_owner:has_dirty(), 'Store update marks the scope State dirty')
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, 'value=2', 'descendant receives the new snapshot')
    F.ok(state.subscription and state.subscription:is_active(), 'scope owns its subscription')
end)

F.test('PlayerScope disposes its Store subscription when unmounted', function ()
    local store = PlayerStore({ value = 1 })
    local owner, binding = mount(PlayerScope({
            store = store,
            child = Reader()
        }))
    local state = binding.root_element.state
    binding:set_root_widget(Text('gone'))
    owner:layout()
    F.ok(state.subscription == nil, 'scope cleared its subscription')

    store:replace({ value = 2 })
    F.ok(not binding.build_owner:has_dirty(), 'unmounted scope is not dirtied')
    F.eq(owner.root.paragraph.text, 'gone', 'unmounted tree remains detached')
end)

F.test('unmounted Provider dependents are removed immediately', function ()
    local owner, binding = mount(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 1 }),
            child = Reader()
        }))
    local provider_element = binding.root_element
    F.eq(next(provider_element.dependents) ~= nil, true, 'reader registered as dependent')

    binding:set_root_widget(PlayerProvider({
            snapshot = PlayerSnapshot({ value = 2 }),
            child = Text('plain')
        }))
    binding:flush_build()
    owner:layout()
    F.eq(next(provider_element.dependents), nil, 'unmounted reader was removed')
end)

F.test('PlayerSelector retains unrelated fields and replaces and disposes Store subscriptions', function ()
    local PlayerSelector = player_context.PlayerSelector
    local builds = 0
    local selector = PlayerSelector({
        selector = function (snapshot)
            return snapshot:get('value')
        end,
        builder = function (value)
            builds = builds + 1
            return Text(tostring(value))
        end
    })
    local first = PlayerStore({ value = 1 })
    local owner, binding = mount(PlayerScope({ store = first, child = selector }))
    local initial_builds = builds
    first:replace({ value = 1, unrelated = 9 })
    binding:flush_build()
    owner:layout()
    F.eq(builds, initial_builds, 'unrelated Store fields preserve the consumer')
    first:replace({ value = 2 })
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '2', 'selected value updates')
    local second = PlayerStore({ value = 3 })
    binding:set_root_widget(PlayerScope({ store = second, child = selector }))
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '3', 'replacement Store selected')
    first:replace({ value = 4 })
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '3', 'old Store cannot update retained consumer')
    binding:set_root_widget(Text('gone'))
    binding:flush_build()
    owner:layout()
    second:replace({ value = 5 })
    F.ok(not binding.build_owner:has_dirty(), 'unmounted selector unsubscribes')
end)

F.test('PlayerSelector respects a manually nested PlayerProvider', function ()
    local store = PlayerStore({ value = 1 })
    local selector = player_context.PlayerSelector({
        selector = function (snapshot)
            return snapshot:get('value')
        end,
        builder = function (value)
            return Text(tostring(value))
        end
    })
    local owner, binding = mount(PlayerScope({
            store = store,
            child = PlayerProvider({ snapshot = PlayerSnapshot({ value = 9 }), child = selector })
        }))
    F.eq(owner.root.paragraph.text, '9', 'nearest manual snapshot wins')
    store:replace({ value = 2 })
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '9', 'outer Store does not override manual provider')
end)

F.test('PlayerSelector full Provider lookup receives nonselected field changes', function ()
    local store = PlayerStore({ value = 1, title = 'first' })
    local selector = player_context.PlayerSelector({
        selector = function (snapshot)
            return snapshot:get('value')
        end,
        builder = function (value, _snapshot, context)
            local snapshot = PlayerProvider.of(context).snapshot
            return Text(tostring(value) .. ':' .. tostring(snapshot:get('title')))
        end
    })
    local owner, binding = mount(PlayerScope({ store = store, child = selector }))
    store:replace({ value = 1, title = 'second' })
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '1:second', 'full dependency upgrades store-only registration')
end)

F.section('player context: internal shared channels and incremental patch')

F.test('PlayerStore progress channel shares derivation, aligns media_generation and disposes idempotently', function ()
    local store = PlayerStore({
        media_generation = 1,
        duration = 100,
        time_pos = 10,
        percent_pos = 10,
        media_title = 'First'
    })
    local channel = store:channel('progress')
    F.eq(store:channel('progress'), channel, 'channel identity is stable per store')
    local initial, initial_gen, initial_rev = channel:get()
    F.eq(initial.time_pos, 10, 'initial channel time_pos')
    F.close(initial.progress, 0.1, 'initial channel progress')
    F.eq(initial_gen, 1, 'initial generation matches snapshot')
    F.eq(initial_rev, 0, 'initial revision starts at 0')

    local first_events, second_events = {}, {}
    local sub_a, sub_b
    sub_a = channel:subscribe(function (value, previous, generation, revision)
        first_events[#first_events + 1] = {
            time_pos = value.time_pos,
            prev_time_pos = previous and previous.time_pos or nil,
            generation = generation,
            revision = revision,
            store_gen = store:get():get('media_generation')
        }
    end)
    sub_b = channel:subscribe(function (value, _, generation, revision)
        second_events[#second_events + 1] = { time_pos = value.time_pos, generation = generation, revision = revision }
    end)
    F.eq(channel:subscription_count(), 2, 'both channel subscriptions are active')

    -- Unrelated field change suppresses channel fan-out.
    store:patch({ media_title = 'Renamed' })
    F.eq(#first_events, 0, 'unrelated field change does not notify progress channel')
    F.eq(#second_events, 0, 'second subscriber also stays quiet on unrelated field')

    -- Progress change notifies both subscribers with aligned generation and revision.
    store:patch({ time_pos = 20, percent_pos = 20 })
    F.eq(#first_events, 1, 'first subscriber receives progress update')
    F.eq(#second_events, 1, 'second subscriber receives progress update')
    F.eq(first_events[1].time_pos, 20, 'new channel time_pos')
    F.eq(first_events[1].prev_time_pos, 10, 'previous channel time_pos')
    F.eq(first_events[1].generation, first_events[1].store_gen, 'generation stays aligned with store snapshot')

    -- Same-path reload at identical 0.0 time still notifies when media_generation increments.
    store:patch({ time_pos = 0, percent_pos = 0 })
    F.eq(#first_events, 2, 'reset to 0 notifies')
    store:patch({ media_generation = 2, time_pos = 0, percent_pos = 0 })
    F.eq(#first_events, 3, 'generation increment at equal 0.0 time notifies channel subscribers')
    F.eq(first_events[3].generation, 2, 'new generation delivered')
    F.eq(first_events[3].store_gen, 2, 'store generation matches during notification')

    -- Disposing during notification is safe and idempotent.
    local dynamic_calls = 0
    local sub_c
    sub_c = channel:subscribe(function ()
        dynamic_calls = dynamic_calls + 1
        sub_c:dispose()
    end)
    store:patch({ time_pos = 5, percent_pos = 5 })
    store:patch({ time_pos = 6, percent_pos = 6 })
    F.eq(dynamic_calls, 1, 'self-disposing subscriber runs once')
    F.eq(sub_c:dispose(), false, 'second dispose is idempotent')
    F.eq(sub_a:dispose(), true, 'first dispose returns true')
    F.eq(sub_a:dispose(), false, 'repeated dispose returns false')
    F.eq(sub_b:dispose(), true, 'second subscriber disposes')
    F.eq(channel:subscription_count(), 0, 'all channel subscriptions detach cleanly')

    F.raises(function ()
        store:channel('unknown_channel')
    end, 'ValueError', 'unknown channel name is rejected')
end)

F.test('PlayerStore.patch isolates caller overrides and preserves snapshot history', function ()
    local initial_tracks = { { id = 1, type = 'audio' } }
    local store = PlayerStore({ time_pos = 1, track_list = initial_tracks, media_title = 'Init' })
    local before = store:get()
    local override_meta = { title = 'Updated' }
    local after = store:patch({ time_pos = 2, metadata = override_meta })
    override_meta.title = 'Mutated'
    F.eq(after:get('time_pos'), 2, 'patch updates targeted scalar')
    F.eq(after:get('metadata').title, 'Updated', 'patch copies and isolates caller override tables')
    F.eq(before:get('time_pos'), 1, 'previous snapshot remains unchanged')
    F.eq(after:get('track_list')[1].id, 1, 'unchanged nested fields stay readable')
    F.raises(function ()
        after:get('track_list')[1].id = 99
    end, 'RuntimeError', 'unchanged nested fields remain read-only')
    F.raises(function ()
        store:patch({ time_pos = math.huge })
    end, 'ValueError', 'patch rejects non-finite numbers')
end)

F.test('PlayerChannelBuilder rebinds across stores and falls back on manual PlayerProvider', function ()
    local PlayerChannelBuilder = player_context.PlayerChannelBuilder
    local first = PlayerStore({ duration = 100, time_pos = 10, percent_pos = 10, media_title = 'A' })
    local second = PlayerStore({ duration = 100, time_pos = 40, percent_pos = 40, media_title = 'B' })
    local builds = 0
    local probe = PlayerChannelBuilder({
        channel = 'progress',
        builder = function (value)
            builds = builds + 1
            return Text(string.format('%.2f', value and value.progress or -1))
        end
    })
    local owner, binding = mount(PlayerScope({ store = first, child = probe }))
    F.eq(owner.root.paragraph.text, '0.10', 'initial progress channel value renders')
    F.eq(builds, 1, 'initial build count')

    first:patch({ media_title = 'A2' })
    binding:flush_build()
    owner:layout()
    F.eq(builds, 1, 'unrelated store patch does not rebuild channel consumer')

    first:patch({ time_pos = 25, percent_pos = 25 })
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '0.25', 'progress update rebuilds channel consumer')
    F.eq(builds, 2, 'single rebuild on progress change')

    binding:set_root_widget(PlayerScope({ store = second, child = probe }))
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '0.40', 'store swap reads new channel value')
    F.eq(first:channel('progress'):subscription_count(), 0, 'old store channel subscription detached')

    binding:set_root_widget(PlayerProvider({
            snapshot = PlayerSnapshot({ duration = 100, time_pos = 75, percent_pos = 75 }),
            child = probe
        }))
    binding:flush_build()
    owner:layout()
    F.eq(owner.root.paragraph.text, '0.75', 'manual store-free Provider falls back cleanly')
    F.eq(second:channel('progress'):subscription_count(), 0, 'second store channel detached on fallback')

    binding:dispose()
end)
