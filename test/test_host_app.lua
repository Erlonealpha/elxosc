-- The mpv app wiring: frame clock, overlay presenter, widget binding, input.
---@namespace test.hostApp
---@using elxosc

-- `host/*` requires `mp`; the suite installs the stub from `test/mp_stub.lua`.
-- See the note in test_widget.lua: the `std.class` / optional-ownership
-- diagnostics are disabled across the suite.generic-constraint-mismatch
---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require('framework')
local std = require('elxlibs.std')

local mp_stub = require('mp_stub')
mp_stub.install()

local fake = mp_stub.fake

local color = require('src.foundation.color')
local geometry = require('src.foundation.geometry')
local key_event = require('src.foundation.key_event')
local text_style = require('src.text.text_style')
local mpv_app = require('host.mpv_app')
local player_app = require 'host.mpv_player_app'
local mpv_input = require('host.mpv_input')
local mpv_primitives = require('host.mpv_primitives')
local mpv_player_context = require('host.mpv_player_context')
local main_layout = require('player.src.composition')
local app_widgets = require('src.widgets.app')
local mpv_define = require('host.mpv_define')
local navigation_mod = require('src.widgets.navigation')
local demo_mod = require('demo')
local layout_widgets = require('widgets')
local basic_widgets = require('material')
local slot_mod = require('define.src.slot')
local state_mod = require('src.widgets.state')
local widget_mod = require('src.widgets.framework')
local player_context = require('player.src.context')
local actions_mod = require('player.src.actions')
local player_layout_mod = require('player.src.layout')

local Color = color.Color
local Offset = geometry.Offset
local KeyEvent = key_event.KeyEvent
local Rect = geometry.Rect
local TextStyle = text_style.TextStyle
local MpDefine = mpv_define.MpDefine
local SlotSpec = slot_mod.SlotSpec
local SlotWrap = slot_mod.SlotWrap
local CompositionAssembler = slot_mod.CompositionAssembler
local State = state_mod.State
local StatefulWidget = widget_mod.StatefulWidget
local Column = layout_widgets.Column
local Text = basic_widgets.Text
local Button = basic_widgets.Button
local Demo = demo_mod.Demo
local DefaultApp = require('player.src.app').DefaultApp
local PlayerStore = player_context.PlayerStore
local PlayerProvider = player_context.PlayerProvider
local MpInput = mpv_input.MpInput
local MpPlayerContext = mpv_player_context.MpPlayerContext
local Page = navigation_mod.Page
local Navigator = navigation_mod.Navigator
local HostActions = actions_mod.HostActions
local PlayerDescriptionLayer = player_layout_mod.PlayerDescriptionLayer

-- Test composition still uses the production Define content slot.
---@param extension Widget?
---@param pages     Page[]?
---@return Widget
local function build_test_app(extension, pages)
    local content = extension or layout_widgets.SizedBox.shrink()
    if pages then
        content = layout_widgets.Stack({ children = { content, Navigator({ pages = pages }) } })
    end
    local registry = slot_mod.ContributionRegistry()
    registry:add('app.extension', content, { op = 'set' }, 'test-app')
    local root = CompositionAssembler(registry:seal()):assemble(main_layout.build_app_description())
    return root
end

local function find_widget_element(element, widget_class)
    if element == nil then
        return nil
    end
    if element.widget and element.widget.__class == widget_class then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_widget_element(child, widget_class)
        if found then
            return found
        end
    end
    return nil
end

---@return Widget
local function scaffold_description()
    return Column({
        children = {
            SlotWrap(SlotSpec({ id = 'slot', allow = { 'set' }, default_op = 'set' })),
            Text('body', {
                style = TextStyle({ font_size = 16, color = Color.rgba255(0xFF, 0xFF, 0xFF) })
            })
        }
    })
end

local function scaffold()
    local result = CompositionAssembler():assemble(scaffold_description())
    return result
end

-- == frame clock ===========================================================

F.section('host app: frame clock')

F.test('frames are rate limited and coalesced', function ()
    mp_stub.reset()
    local clock = mpv_app.MpFrameClock(1 / 60)
    clock:request_frame()
    clock:request_frame()
    F.eq(#fake.timeouts, 1, 'one timer for two requests')
end)

F.test('the display fps sets the delay', function ()
    mp_stub.reset()
    fake.fps = 30
    local app = mpv_app.App(scaffold())
    F.close(app.clock.delay, 1 / 30, 'delay follows display-fps')
    F.ok(app.widgets_binding:is_initialized(), 'shared widgets binding initialized')
    F.eq(app.binding.binding, app.widgets_binding, 'tree attaches to shared binding')
end)

-- == presenter =============================================================

F.section('host app: presenter')

F.test('an identical frame is not pushed twice', function ()
    mp_stub.reset()
    local app = mpv_app.App(scaffold())
    fake.timeouts = {}
    app:render()
    local updates = fake.overlay.updates
    app:render()
    F.eq(fake.overlay.updates, updates, 'second identical frame skipped')
end)

F.test('the overlay carries the ASS text and the resolution', function ()
    mp_stub.reset()
    local app = mpv_app.App(scaffold())
    app:render()
    F.eq(fake.overlay.format, 'ass-events', 'format')
    F.eq(fake.overlay.res_x, 1280, 'res_x from get_osd_size')
    F.eq(fake.overlay.res_y, 720, 'res_y from get_osd_size')
    F.ok(fake.overlay.data ~= nil and #fake.overlay.data > 0, 'ASS payload emitted')
end)

F.test('interactive input installs a precise area and consumes double-click', function ()
    mp_stub.reset()
    local clicks = 0
    local app = mpv_app.App(Button({
            label = 'OK',
            on_click = function () clicks = clicks + 1 end
        }))
    app:render()

    local binding = fake.binding_sections['elxosc-input']
    F.ok(binding ~= nil, 'interactive section is defined')
    ---@type table?
    local double_binding
    ---@type table[]
    local entries = binding.list
    for _, entry in ipairs(entries) do
        if entry[1] == 'mbtn_left_dbl' then
            double_binding = entry
        end
    end
    F.ok(double_binding ~= nil, 'left double-click is claimed by the UI section')
    local double_callback = double_binding[2] --[[@as fun()]]
    double_callback()
    F.eq(clicks, 0, 'double-click does not synthesize a button click')

    local areas = fake.mouse_areas['elxosc-input']
    F.ok(areas ~= nil and #areas >= 2, 'input area is cleared and then installed')
    local installed = areas[#areas]
    F.ok(installed.x1 > installed.x0 and installed.y1 > installed.y0, 'interactive area has positive bounds')
end)

F.test('separate interactive regions use separate mpv sections', function ()
    mp_stub.reset()
    local app = mpv_app.App(Column({
            children = {
                Button({ label = 'one', on_click = function () end }),
                Button({ label = 'two', on_click = function () end })
            }
        }))
    app:render()

    local first_history = fake.mouse_areas['elxosc-input']
    local second_history = fake.mouse_areas['elxosc-input-2']
    F.ok(first_history ~= nil and second_history ~= nil, 'each interactive region has its own section')
    if first_history == nil or second_history == nil then
        return
    end
    local first = first_history[#first_history]
    local second = second_history[#second_history]
    F.ok(first.x1 > first.x0 and first.y1 > first.y0, 'first area has positive bounds')
    F.ok(second.x1 > second.x0 and second.y1 > second.y0, 'second area has positive bounds')
    F.ok(first.y0 < second.y0, 'separate areas preserve the controls\' relative positions')
    F.ok(fake.bindings_enabled_sections['elxosc-input'] ~= nil, 'first input section is enabled')
    F.ok(fake.bindings_enabled_sections['elxosc-input-2'] ~= nil, 'second input section is enabled')
end)

F.test('a passive root leaves default mpv input available', function ()
    mp_stub.reset()
    local app = mpv_app.App(scaffold())
    app:render()
    F.ok(fake.binding_sections['elxosc-input'] ~= nil, 'input section is defined once')
    F.ok(fake.bindings_enabled_sections['elxosc-input'] == nil, 'passive scaffold does not enable input section')
    local areas = fake.mouse_areas['elxosc-input']
    local cleared = areas and areas[#areas]
    F.ok(
        cleared ~= nil and cleared.x0 == cleared.x1 and cleared.y0 == cleared.y1,
        'passive scaffold clears its input area'
    )
end)

F.test('display resize schedules a fresh layout and input-area update', function ()
    mp_stub.reset()
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () end }))
    app:render()
    mp_stub.pump()
    fake.timeouts = {}
    fake.osd_width, fake.osd_height = 640, 360
    for _, event in ipairs(fake.events) do
        if event.name == 'osd-dimensions' then
            event.cb(nil, nil)
        end
    end
    F.eq(app.display.width, 640, 'display width updated')
    F.eq(app.display.height, 360, 'display height updated')
    F.ok(#fake.timeouts > 0, 'resize requests a frame')
    mp_stub.pump()
    local areas = fake.mouse_areas['elxosc-input']
    local installed = areas[#areas]
    F.ok(installed.x1 > installed.x0 and installed.y1 > installed.y0, 'input area remains installed after resize')
end)

F.test('root replacement cancels capture and clears old areas', function ()
    mp_stub.reset()
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () end }))
    app:render()
    fake.mouse = { x = 5, y = 5, hover = true }
    for _, event in ipairs(fake.events) do
        if event.name == 'mouse-pos' then event.cb(nil, fake.mouse) end
    end
    fake.bindings.list[1][3]()
    F.ok(fake.bindings_enabled_sections['elxosc-input'] ~= nil, 'capture starts')
    app:set_root_widget(scaffold())
    app.binding:flush_build()
    app:render()
    local areas = fake.mouse_areas['elxosc-input']
    local cleared = areas[#areas]
    F.ok(fake.bindings_enabled_sections['elxosc-input'] == nil, 'old input section is disabled')
    F.ok(cleared.x0 == cleared.x1 and cleared.y0 == cleared.y1, 'old area is cleared')
end)

F.test('shutdown clears input sections and areas', function ()
    mp_stub.reset()
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () end }))
    app:render()
    fake.log['event:shutdown']()
    local areas = fake.mouse_areas['elxosc-input']
    local cleared = areas[#areas]
    F.ok(fake.bindings_enabled_sections['elxosc-input'] == nil, 'input section disabled on shutdown')
    F.ok(cleared.x0 == cleared.x1 and cleared.y0 == cleared.y1, 'input area cleared on shutdown')
end)

F.test('shutdown removes App and mouse property observers', function ()
    mp_stub.reset()
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () end }))
    app:render()
    local callbacks = {}
    for _, event in ipairs(fake.events) do
        callbacks[#callbacks + 1] = event.cb
    end
    app:shutdown()
    F.ok(app.widgets_binding:is_initialized(), 'shared binding survives App shutdown')
    F.ok(app.binding._disposed, 'tree owner is disposed')
    F.eq(#fake.unobserved, #callbacks, 'all App and mouse observers are removed')
    for _, callback in ipairs(callbacks) do
        callback('stale', nil)
    end
    F.ok(not app.scheduler:is_frame_scheduled(), 'stale callbacks do not schedule frames')
end)

F.test('a new input instance clears old numbered sections', function ()
    mp_stub.reset()
    local first = mpv_app.App(Column({
            children = {
                Button({ label = 'one', on_click = function () end }),
                Button({ label = 'two', on_click = function () end })
            }
        }))
    first:render()
    mp_stub.reset()
    local second = mpv_app.App(scaffold())
    second:render()
    F.ok(fake.bindings_enabled_sections['elxosc-input-2'] == nil, 'old numbered input section is disabled')
    local areas = fake.mouse_areas['elxosc-input-2']
    local cleared = areas and areas[#areas]
    F.ok(cleared ~= nil and cleared.x0 == cleared.x1 and cleared.y0 == cleared.y1, 'old numbered input area is cleared')
end)

F.test('the demo exposes anchors, nominal icons and static animation output', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(Demo(), {
        player_store = PlayerStore({ demo_count = 7, demo_event = 'context' })
    })
    app:render()
    F.contains(fake.overlay.data, '\\an5', 'center text anchor')
    F.contains(fake.overlay.data, '\\an3', 'bottom-right text anchor')
    F.contains(fake.overlay.data, '\\fnMaterial Symbols Rounded', 'icon font')
    F.contains(fake.overlay.data, 'Frame-clock OffsetBox', 'paint-only offset demo label')
    F.contains(fake.overlay.data, 'PlayerContext', 'PlayerContext panel output')
    F.contains(fake.overlay.data, 'count=7', 'PlayerContext snapshot count')
    F.contains(fake.overlay.data, 'event=context', 'PlayerContext snapshot event')
end)

F.test('the demo updates its PlayerContext panel on the next frame', function ()
    mp_stub.reset()
    local store = PlayerStore({ demo_count = 1, demo_event = 'initial' })
    local app = player_app.PlayerHostApp(Demo(), { player_store = store })
    app:render()
    F.contains(fake.overlay.data, 'count=1', 'initial PlayerContext count')
    F.contains(fake.overlay.data, 'event=initial', 'initial PlayerContext event')

    store:replace({ demo_count = 2, demo_event = 'updated' })
    mp_stub.pump()
    F.contains(fake.overlay.data, 'count=2', 'updated PlayerContext count')
    F.contains(fake.overlay.data, 'event=updated', 'updated PlayerContext event')
end)

F.test('the demo exposes finite scale box and clip output', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(Demo())
    app:render()
    F.contains(fake.overlay.data, 'Scale boxes', 'scale box demo label')
    F.contains(fake.overlay.data, '\\fscx', 'finite text scale output')
    F.contains(fake.overlay.data, '\\clip', 'fitted box clip output')
    F.contains(fake.overlay.data, 'cover crop', 'cover example output')
    F.contains(fake.overlay.data, 'TransformBox', 'paint-only transform output')
    F.contains(fake.overlay.data, 'LayoutScaleBox', 'layout scale output')
    F.contains(fake.overlay.data, 'Scale tap', 'animated scale button output')
end)

-- == widget binding ========================================================

F.section('host app: widget binding')

F.test('build() returns a widget and the app builds the render tree', function ()
    mp_stub.reset()
    local app = mpv_app.App(scaffold())
    F.ok(app.owner.root ~= nil, 'the binding mounted a render root')
    F.eq(#app.owner.root:children(), 1, 'the empty slot contributed nothing')
end)

F.test('set_root_widget swaps the tree', function ()
    mp_stub.reset()
    local app = mpv_app.App(scaffold())
    app:set_root_widget(Column({ children = { Text('one') } }))
    app.binding:flush_build()
    app.owner:layout()
    F.eq(app.owner.root:children()[1].paragraph.text, 'one', 'root replaced')
end)

F.test('input section callbacks and stack order are cached across geometry-only frames', function ()
    mp_stub.reset()
    local app = mpv_app.App(Column({
            children = {
                Button({ label = 'one', on_click = function () end }),
                Button({ label = 'two', on_click = function () end })
            }
        }))
    app:render()
    local first = fake.binding_sections['elxosc-input']
    local second = fake.binding_sections['elxosc-input-2']
    local enables = #fake.enable_history
    app.owner:mark_needs_layout()
    app:render()
    F.eq(fake.binding_sections['elxosc-input'], first, 'first callback table is reused')
    F.eq(fake.binding_sections['elxosc-input-2'], second, 'second callback table is reused')
    F.eq(#fake.enable_history, enables, 'same section stack is not re-enabled')
    F.eq(fake.enable_history[1], 'elxosc-input', 'first region is registered first')
    F.eq(fake.enable_history[2], 'elxosc-input-2', 'later region is on top')
end)

F.test('host primitives and input use minimal owner interfaces', function ()
    mp_stub.reset()
    F.eq(mpv_app.MpFrameClock, mpv_primitives.MpFrameClock, 'App re-exports the single clock class')
    F.eq(mpv_app.AssPresenter, mpv_primitives.AssPresenter, 'App re-exports the single presenter class')

    local events = {}
    local activity = 0
    local frames = 0
    local owner = {} --[[@as any]]
    owner.dispatch_pointer_result = function (_, event)
        events[#events + 1] = event
        return { capture = false }
    end
    owner.pointer_regions = function ()
        return {}
    end
    owner.clear_hover = function () end
    owner.cancel_pointer = function () end
    owner.has_pointer_capture = function ()
        return false
    end
    local input = MpInput({
        owner = owner,
        get_viewport = function ()
            return geometry.Rect(0, 0, 1280, 720)
        end,
        notify_activity = function ()
            activity = activity + 1
        end,
        request_frame = function ()
            frames = frames + 1
        end,
        get_can_pop = function ()
            return false
        end,
        handle_key = function ()
            return false
        end
    })

    F.eq(input.app, nil, 'input does not retain the whole App')
    input.x, input.y = 10, 20
    input:_dispatch('wheel', 1)
    F.eq(#events, 1, 'minimal owner receives structured input')
    F.eq(activity, 1, 'activity callback is invoked')
    F.eq(frames, 1, 'frame callback is invoked')
    input:shutdown()
end)

F.test('host ESC section is enabled only when Navigator can pop', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(build_test_app(Text('extension'), {
            Page({ key = 'home', builder = function () return Text('home') end }),
            Page({ key = 'child', builder = function () return Text('child') end })
        }))
    app:render()
    F.ok(fake.binding_sections['elxosc-navigation'] ~= nil, 'navigation section is defined')
    F.ok(fake.bindings_enabled_sections['elxosc-navigation'] ~= nil, 'ESC section is enabled with a poppable route')
    local navigation = fake.binding_sections['elxosc-navigation'].list[1][2]
    navigation()
    mp_stub.pump()
    local navigator_element = find_widget_element(app.binding.root_element, Navigator)
    F.eq(#navigator_element.state.routes, 1, 'host ESC pops the current Page')
    app:render()
    F.ok(fake.bindings_enabled_sections['elxosc-navigation'] == nil, 'ESC section is disabled at the root route')
end)

F.test('DefaultApp extension controls remain clickable above Main activity surface', function ()
    mp_stub.reset()
    local clicks = 0
    local app = player_app.PlayerHostApp(build_test_app(Button({
                label = 'Demo',
                on_click = function () clicks = clicks + 1 end
            })))
    app:render()
    app.owner:dispatch_pointer('down', Offset(20, 20), 'left')
    app.owner:dispatch_pointer('up', Offset(20, 20), 'left')
    F.eq(clicks, 1, 'extension button receives click through Main activity surface')
end)

F.test('host mouse activity restores a hidden Main without intercepting clicks', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(build_test_app(Text('extension')))
    local default_element = find_widget_element(app.binding.root_element, DefaultApp)
    F.ok(default_element ~= nil, 'DefaultApp is mounted')
    if default_element == nil then
        return
    end
    default_element.state:hide_main()
    F.ok(not default_element.state.main_controller.visible, 'Main is hidden before activity')
    app:notify_activity()
    F.ok(default_element.state.main_controller.visible, 'mouse activity restores Main')
end)

F.test('host keyboard routing reaches the open description panel', function ()
    mp_stub.reset()
    local opened
    local store = PlayerStore({
        description = 'Open https://example.test/one or https://example.test/two.'
    })
    local actions = HostActions({
        open_url = function (url)
            opened = url
        end
    })
    local app = player_app.PlayerHostApp(build_test_app(), {
        player_store = store,
        actions = actions
    })
    app:render()
    local layer = find_widget_element(app.binding.root_element, PlayerDescriptionLayer)
    F.ok(layer ~= nil, 'description layer is mounted in the host app')
    if layer == nil then
        return
    end
    local preview = layer.widget.bounds
    local preview_point = Offset((preview.left + 10) * 1.5, (preview.top + preview:height() / 2) * 1.5)
    app.owner:dispatch_pointer('down', preview_point, 'left')
    app.owner:dispatch_pointer('up', preview_point, 'left')
    app.binding:flush_build()
    app.owner:layout()
    F.ok(layer.state.open, 'description panel opens from host pointer input')
    F.ok(app:_can_handle_key(), 'navigation section claims panel keyboard input')
    app:_handle_key(KeyEvent({ key = 'TAB', type = 'press' }))
    app:_handle_key(KeyEvent({ key = 'ENTER', type = 'press' }))
    F.eq(opened, 'https://example.test/two', 'host keyboard opens selected link')
    F.ok(app:_handle_key(KeyEvent({ key = 'ESC', type = 'press' })), 'host keyboard closes panel')
    F.ok(not layer.state.open, 'panel closes through host keyboard routing')
    app:shutdown()
end)

F.test('keyboard routing reads live capabilities across root replacements', function ()
    mp_stub.reset()
    local app = mpv_app.App(Column({ children = { Text('first'), Text('second') } }))
    app:render()
    local layer_state
    ---@class KeyboardCacheProbeState: State
    ---@field enabled boolean
    ---@overload fun(): self
    local ProbeState = std.class.new('KeyboardCacheProbeState', State)
    function ProbeState:__init()
        State.__init(self)
        self.enabled = false
        layer_state = self
    end
    function ProbeState:can_handle_key()
        return self.enabled
    end
    function ProbeState:handle_key()
        return true
    end
    function ProbeState:build()
        return Text('keyboard probe')
    end
    ---@class KeyboardCacheProbe: StatefulWidget
    ---@overload fun(): self
    local Probe = std.class.new('KeyboardCacheProbe', StatefulWidget)
    function Probe:create_state()
        return ProbeState()
    end
    app:set_root_widget(Probe())
    app:render()
    F.ok(not app:_can_handle_key(), 'new target initially has no capability')
    layer_state.enabled = true
    F.ok(app:_can_handle_key(), 'live capability change needs no geometry or rebuild')
    F.ok(app:_handle_key(KeyEvent({ key = 'ESC', type = 'press' })), 'live target handles key')
    layer_state.enabled = false
    F.ok(not app:_can_handle_key(), 'live capability loss releases claim')
    local retained_cache = app._keyboard_cache
    app:set_root_widget(Text('replacement'))
    F.eq(retained_cache.value, nil, 'replacement immediately releases cached target references')
    app:render()
    F.ok(not app:_can_handle_key(), 'removed State cannot keep keyboard claim')
    app:shutdown()
    F.eq(app._keyboard_cache, nil, 'shutdown releases the cache container')
end)

F.test('keyboard routing preserves reverse child priority and forward Navigator fallback', function ()
    mp_stub.reset()
    local app = mpv_app.App(Column({
            children = {
                Navigator({
                    key = 'first-nav',
                    pages = { Page({ key = 'first', builder = function () return Text('first') end }) }
                }),
                Navigator({
                    key = 'second-nav',
                    pages = {
                        Page({
                            key = 'second',
                            builder = function () return Text('second') end
                        })
                    }
                })
            }
        }))
    app:render()
    local states = {}
    local function collect(element)
        if element.widget.__class == Navigator then
            states[#states + 1] = element.state
        end
        for _, child in ipairs(element:element_children()) do
            collect(child)
        end
    end
    collect(app.binding.root_element)
    F.eq(app:_navigation_state(), states[1], 'Navigator fallback retains forward preorder')
    local called = {}
    for index, state in ipairs(states) do
        state.can_handle_key = function ()
            return true
        end
        state.handle_key = function ()
            called[#called + 1] = index
            return index == 1
        end
    end
    F.ok(app:_handle_key(KeyEvent({ key = 'ESC', type = 'press' })), 'lower target handles after false')
    F.eq(table.concat(called, ','), '2,1', 'key targets retain reverse child order')
    local first_widget = states[1].widget --[[@as Widget]]
    local second_widget = states[2].widget --[[@as Widget]]
    app:set_root_widget(Column({ children = { second_widget, first_widget } }))
    app:render()
    F.eq(app:_navigation_state(), states[2], 'keyed reorder retains the original State instance')
    F.eq(app:_navigation_state().widget, second_widget, 'fallback follows the new first child')
    app:shutdown()
end)

F.test('ModernX bottom hover policy reveals Main only in the hover zone', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(build_test_app(Text('extension')))
    local default_element = find_widget_element(app.binding.root_element, DefaultApp)
    F.ok(default_element ~= nil, 'DefaultApp is mounted')
    if default_element == nil then
        return
    end
    local viewport = Rect(0, 0, 1280, 720)
    default_element.state:hide_main()
    app:notify_activity(10, 457, viewport)
    F.ok(
        not default_element.state.main_controller.visible,
        'activity one pixel above the bottom zone does not reveal Main'
    )
    app:notify_activity(10, 457.5, viewport)
    F.ok(default_element.state.main_controller.visible, 'activity at the bottom-zone boundary reveals Main')
    app:notify_activity(10, 300, viewport)
    F.ok(not default_element.state.main_controller.visible, 'activity outside both hover zones hides visible Main')
end)

F.test('Main wake zones follow live scale changes and viewport resize', function ()
    mp_stub.reset()
    local function root(scale)
        return require('player.src.app').DefaultApp({
            main = require('player.src.app').Main({ scale = scale, window_top_bar = 'yes' }),
            auto_hide_bottom_hover = true,
            auto_hide_top_hover = true
        })
    end
    local app = player_app.PlayerHostApp(root(2))
    app:render()
    local default_element = find_widget_element(app.binding.root_element, DefaultApp)
    local state = default_element.state
    state:hide_main()
    app:notify_activity(10, 369, Rect(0, 0, 1280, 720))
    F.ok(not state.main_controller.visible, 'scale 2 excludes points above the 350px bottom zone')
    app:notify_activity(10, 370, Rect(0, 0, 1280, 720))
    F.ok(state.main_controller.visible, 'scale 2 includes the bottom-zone boundary')
    state:hide_main()
    app:notify_activity(10, 79, Rect(0, 0, 1280, 720))
    F.ok(state.main_controller.visible, 'scale 2 expands the top zone to 80px')
    app:set_root_widget(root(1))
    app:render()
    state:hide_main()
    app:notify_activity(10, 79, Rect(0, 0, 1280, 720))
    F.ok(not state.main_controller.visible, 'updated scale removes the old top wake area')
    app:notify_activity(10, 39, Rect(0, 0, 640, 360))
    F.ok(state.main_controller.visible, 'resized viewport retains the 40px top zone')
    state:hide_main()
    app:notify_activity(10, 185, Rect(0, 0, 640, 360))
    F.ok(state.main_controller.visible, 'resized viewport locates the scaled bottom boundary')
    app:shutdown()
end)

F.test('ModernX top hover policy reveals Main only in the top zone', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(build_test_app(Text('extension')))
    local default_element = find_widget_element(app.binding.root_element, DefaultApp)
    F.ok(default_element ~= nil, 'DefaultApp is mounted')
    if default_element == nil then
        return
    end
    local viewport = Rect(0, 0, 1280, 720)

    default_element.state:hide_main()
    app:notify_activity(10, 0, viewport)
    F.ok(default_element.state.main_controller.visible, 'activity at the top edge reveals Main')

    default_element.state:hide_main()
    app:notify_activity(10, 59, viewport)
    F.ok(default_element.state.main_controller.visible, 'top-zone activity below the scaled 60px boundary reveals Main')

    default_element.state:hide_main()
    app:notify_activity(10, 60, viewport)
    F.ok(not default_element.state.main_controller.visible, 'activity at the top-zone boundary does not reveal Main')

    app:notify_activity(10, 61, viewport)
    F.ok(not default_element.state.main_controller.visible, 'activity below the top zone does not reveal Main')

    app:notify_activity(10, 300, viewport)
    F.ok(not default_element.state.main_controller.visible, 'middle activity does not reveal hidden Main')

    app:notify_activity(10, 139, Rect(0, 100, 1280, 820))
    F.ok(default_element.state.main_controller.visible, 'top-zone activity follows the resized viewport origin')
end)

F.test('window snapshot gates top hover and updates the live Main policy', function ()
    mp_stub.reset()
    local store = PlayerStore({ fullscreen = false, border = true, title_bar = true })
    local app = player_app.PlayerHostApp(build_test_app(Text('extension')), {
        player_store = store
    })
    local default_element = find_widget_element(app.binding.root_element, DefaultApp)
    F.ok(default_element ~= nil, 'DefaultApp is mounted')
    if default_element == nil then
        return
    end
    local viewport = Rect(0, 0, 1280, 720)

    default_element.state:hide_main()
    app:notify_activity(10, 0, viewport)
    F.ok(not default_element.state.main_controller.visible, 'normal bordered window does not create a top wake zone')

    store:replace({ fullscreen = true, border = true, title_bar = true })
    app.binding:flush_build()
    default_element.state:hide_main()
    app:notify_activity(10, 0, viewport)
    F.ok(default_element.state.main_controller.visible, 'fullscreen snapshot enables the top wake zone')

    store:replace({ fullscreen = false, border = false, title_bar = true })
    app.binding:flush_build()
    default_element.state:hide_main()
    app:notify_activity(10, 0, viewport)
    F.ok(default_element.state.main_controller.visible, 'borderless snapshot enables the top wake zone')
end)

F.test('activity and resize do not cancel an active pointer capture', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(build_test_app(Button({
                label = 'extension',
                on_click = function () end
            })))
    app:render()
    local captured = app.owner:dispatch_pointer_result('down', Offset(20, 20), 'left')
    F.ok(captured.capture and app.owner:has_pointer_capture(), 'extension press starts pointer capture')

    app:notify_activity(10, 300, Rect(0, 0, 1280, 720))
    F.ok(app.owner:has_pointer_capture(), 'outside-zone activity does not cancel capture during fade')

    fake.osd_width, fake.osd_height = 640, 360
    for _, event in ipairs(fake.events) do
        if event.name == 'osd-dimensions' then
            event.cb(nil, nil)
        end
    end
    F.ok(app.owner:has_pointer_capture(), 'resize preserves pointer capture')
end)

F.test('root replacement removes stale Main activity listeners', function ()
    mp_stub.reset()
    local app = player_app.PlayerHostApp(build_test_app(Text('extension')))
    local old_default = find_widget_element(app.binding.root_element, DefaultApp)
    F.ok(old_default ~= nil, 'old DefaultApp is mounted')
    if old_default == nil then
        return
    end
    local old_controller = old_default.state.main_controller
    app:set_root_widget(build_test_app(Text('replacement')))
    app.binding:flush_build()
    F.ok(next(old_controller._listeners) == nil, 'old Main listener is removed after root replacement')
    app:notify_activity(10, 0, Rect(0, 0, 1280, 720))
    F.ok(app.binding.root_element ~= nil, 'replacement tree remains active')
end)

F.test('a set_state rebuild lands in the next frame', function ()
    mp_stub.reset()

    ---@class CounterState: State
    ---@field value integer
    ---@overload fun(): self
    local CounterState = std.class.new('CounterState', State)
    function CounterState:__init()
        self.value = 0
    end
    function CounterState:build()
        return Text('v' .. self.value)
    end

    ---@class Counter: StatefulWidget
    ---@overload fun(key: any?): self
    local Counter = std.class.new('Counter', StatefulWidget)
    function Counter:create_state()
        return CounterState()
    end

    local app = mpv_app.App(Column({ children = { Counter() } }))
    -- reach the live state through the element tree
    local child = find_widget_element(app.binding.root_element, Counter)
    F.ok(child ~= nil, 'counter element is mounted below WidgetsApp')
    if child == nil then
        return
    end
    child.state:set_state(function ()
        child.state.value = 7
    end)

    app.binding:flush_build()
    app.owner:layout()
    F.eq(app.owner.root:children()[1].paragraph.text, 'v7', 'rebuilt with the new state')
end)

F.test('a PlayerStore update rebuilds the app through PlayerScope', function ()
    mp_stub.reset()
    ---@class PlayerReader: StatelessWidget
    ---@overload fun(key: any?): self
    local Reader = std.class.new('PlayerReader', widget_mod.StatelessWidget)
    function Reader:build(context)
        return Text('v' .. PlayerProvider.snapshot_of(context).value)
    end

    local store = PlayerStore({ value = 1 })
    local app = player_app.PlayerHostApp(Reader(), { player_store = store })
    app:render()
    F.eq(app.owner.root.paragraph.text, 'v1', 'initial snapshot reaches the root')

    store:replace({ value = 2 })
    F.ok(#fake.timeouts > 0, 'store update schedules a frame')
    mp_stub.pump()
    F.eq(app.owner.root.paragraph.text, 'v2', 'next frame renders the new snapshot')
end)

F.test('App attaches and disposes the default player property observers', function ()
    mp_stub.reset()
    local store = PlayerStore()
    local context = MpPlayerContext(store)
    local app = player_app.PlayerHostApp(Text('player'), {
        player_store = store,
        player_context = context
    })
    F.ok(context:subscription('time-pos') ~= nil, 'App attaches the default time observer')
    F.ok(context:subscription('percent-pos') ~= nil, 'App attaches the default percent observer')
    F.ok(context:capability_subscription('thumbfast') ~= nil, 'App attaches the optional thumbfast capability observer')
    F.ok(context:capability_subscription('yt_dlp') ~= nil, 'App attaches the optional yt-dlp capability observer')
    F.ok(
        context:capability_subscription('sponsorblock') ~= nil,
        'App attaches the optional SponsorBlock capability observer'
    )
    app:shutdown()
    F.eq(context:subscription('time-pos'), nil, 'App shutdown disposes player observers')
    F.eq(context:capability_subscription('thumbfast'), nil, 'App shutdown disposes the thumbfast capability observer')
    F.eq(context:capability_subscription('yt_dlp'), nil, 'App shutdown disposes the yt-dlp capability observer')
    F.eq(
        context:capability_subscription('sponsorblock'), nil,
        'App shutdown disposes the SponsorBlock capability observer'
    )
end)

F.test('shutdown unmounts PlayerScope subscriptions', function ()
    mp_stub.reset()
    ---@class ShutdownPlayerReader: StatelessWidget
    ---@overload fun(key: any?): self
    local Reader = std.class.new('ShutdownPlayerReader', widget_mod.StatelessWidget)
    function Reader:build(context)
        return Text('v' .. PlayerProvider.snapshot_of(context).value)
    end

    local store = PlayerStore({ value = 1 })
    local app = player_app.PlayerHostApp(Reader(), { player_store = store })
    app:render()
    local scope_element = find_widget_element(app.binding.root_element, player_context.PlayerScope)
    F.ok(scope_element ~= nil, 'PlayerScope is mounted below WidgetsApp')
    if scope_element == nil then
        return
    end
    local scope_state = scope_element.state
    F.ok(scope_state.subscription and scope_state.subscription:is_active(), 'scope is subscribed')

    fake.log['event:shutdown']()
    F.ok(scope_state.subscription == nil, 'shutdown disposes the scope subscription')
    store:replace({ value = 2 })
    F.ok(not app.binding.build_owner:has_dirty(), 'disposed scope is not dirtied')
end)

F.test('host input bindings deliver a left click to Button', function ()
    mp_stub.reset()
    local clicks = 0
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () clicks = clicks + 1 end }))
    app:render()
    fake.mouse = { x = 5, y = 5, hover = true }
    for _, event in ipairs(fake.events) do
        if event.name == 'mouse-pos' then
            event.cb(nil, fake.mouse)
        end
    end
    F.ok(fake.bindings_enabled ~= nil, 'button enables mouse bindings')
    fake.bindings.list[1][3]()
    fake.bindings.list[1][2]()
    F.eq(clicks, 1, 'host delivered click')
end)

F.test('host capture keeps the press routed after leaving the button', function ()
    mp_stub.reset()
    local clicks = 0
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () clicks = clicks + 1 end }))
    app:render()
    fake.mouse = { x = 5, y = 5, hover = true }
    for _, event in ipairs(fake.events) do
        if event.name == 'mouse-pos' then event.cb(nil, fake.mouse) end
    end
    local bindings = fake.bindings.list
    bindings[1][3]()
    fake.mouse = { x = 5000, y = 5000, hover = true }
    bindings[1][2]()
    F.eq(clicks, 0, 'release reads the mouse position before its observer is notified')
end)

F.test('host normalizes structured button, wheel and double-click fields', function ()
    mp_stub.reset()
    local app = mpv_app.App(Button({ label = 'OK', on_click = function () end }))
    app:render()
    local events = {}
    ---@diagnostic disable-next-line: duplicate-set-field
    function app.owner:dispatch_pointer_result(event)
        events[#events + 1] = event
        return { handled = true, capture = event.type == 'down', stop_propagation = true }
    end

    fake.time = 12.5
    app.input:_dispatch('down', 'middle', 'elxosc-input')
    local down = events[#events]
    F.eq(down.button, 'middle', 'middle button')
    F.ok(down.buttons ~= nil and down.buttons.middle, 'held middle button')
    F.eq(down.pointer_id, 1, 'mouse pointer id')
    F.eq(down.source, 'mouse', 'mouse source')
    F.eq(down.timestamp, 12.5, 'mouse timestamp')
    F.ok(fake.bindings_enabled_sections['elxosc-input'] ~= nil, 'structured capture keeps the section enabled')

    app.input:_dispatch('up', 'middle', 'elxosc-input')
    local up = events[#events]
    F.ok(up.buttons ~= nil and not up.buttons.middle, 'released middle button')

    app.input:_dispatch('wheel', { x = -1, y = 0 }, 'elxosc-wheel')
    local wheel = events[#events]
    F.eq(wheel.delta_x, -1, 'horizontal wheel delta')
    F.eq(wheel.delta_y, 0, 'horizontal wheel vertical delta')
    F.ok(wheel.data ~= nil and wheel.data.x == -1, 'legacy wheel payload')

    app.input:_dispatch('double', 'left', 'elxosc-input')
    local double = events[#events]
    F.eq(double.button, 'left', 'double-click button')
    F.eq(double.click_count, 2, 'double-click count')
end)

-- == the whole entry point =================================================

F.section('host app: define window over a live app')

F.test('binds are applied to a fresh scaffold and mounted', function ()
    mp_stub.reset()
    local define = MpDefine({ builtins = { Text = Text } })
    define:listen()
    fake.log['define_start']()
    fake.log['define']('scope_a', "bind('slot', Text('bound'))")
    fake.log['define_end']()

    local app = mpv_app.App(scaffold())
    local updates = 0
    define.on_sealed = function ()
        updates = updates + 1
        app:set_root_widget(define:assemble(scaffold_description()))
    end
    F.ok(not define:is_sealed(), 'legacy end leaves the default scaffold mounted')
    define:close()
    define:close()
    F.eq(updates, 1, 'deadline updates the same app once')
    app.binding:flush_build()
    app.owner:layout()

    F.eq(app.owner.root:children()[1].paragraph.text, 'bound', 'the bound widget rendered')
end)

F.test('an unbound slot costs no render node', function ()
    mp_stub.reset()
    local app = mpv_app.App(scaffold())
    app.binding:flush_build()
    app.owner:layout()
    F.eq(#app.owner.root:children(), 1, 'only the body remains')
end)

F.test('host mouse leave hides Main consistently with leaving the hover zone', function ()
    mp_stub.reset()
    local store = PlayerStore({ idle_active = false, duration = 60, time_pos = 5, fullscreen = true })
    local app = player_app.PlayerHostApp(DefaultApp({
            auto_hide_bottom_hover = true,
            auto_hide_top_hover = true,
            auto_hide_fade_duration = 0
        }), { player_store = store })
    app:render()
    local default_element = find_widget_element(app.binding.root_element, DefaultApp)
    F.ok(default_element ~= nil, 'DefaultApp mounted')
    if default_element == nil then
        return
    end
    local function emit_mouse(mouse)
        fake.mouse = mouse
        for _, event in ipairs(fake.events) do
            if event.name == 'mouse-pos' then
                event.cb(nil, mouse)
            end
        end
    end

    default_element.state:hide_main()
    emit_mouse({ x = 200, y = 700, hover = true })
    F.ok(default_element.state.main_controller.visible, 'bottom-zone pointer reveals Main')
    emit_mouse({ x = 200, y = 700, hover = false })
    F.ok(not default_element.state.main_controller.visible, 'pointer leaving window hides visible Main')

    store:patch({ idle_active = true })
    app:render()
    emit_mouse({ x = 200, y = 700, hover = true })
    F.ok(default_element.state.main_controller.visible, 'bottom-zone hover reveals idle Main chrome')
    emit_mouse({ x = 200, y = 700, hover = false })
    F.ok(
        not default_element.state.main_controller.visible,
        'pointer leaving window hides idle Main chrome consistently with playback'
    )
    app:render()
    F.contains(
        app.presenter._last_data or '', 'Drop files or URLs here to play',
        'idle logo and welcome text remain rendered after idle Main hides'
    )
    app:shutdown()
end)
