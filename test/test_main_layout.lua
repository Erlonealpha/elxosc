-- N1 application composition: one DefaultApp with stable Main, Extension and
-- WindowLayer boundaries.  The old nine-region scaffold is intentionally gone.
---@namespace test.mainlayout
---@using elxosc
---@diagnostic disable: undefined-field, inject-field, need-check-nil, unused

local F = require('framework')
local std = require('elxlibs.std')

local constraints_mod = require('src.layout.constraints')
local geometry = require('src.foundation.geometry')
local text_layout = require('src.text.text_layout')
local render_owner = require('src.render.render_owner')
local binding_mod = require('src.widgets.binding')
local slot_mod = require('define.src.slot')
local basic_widgets = require('material')
local player_widgets = require('player')
local layout_widgets = require('widgets')
local widget_mod = require('src.widgets.framework')
local state_mod = require('src.widgets.state')
local frame_clock_mod = require('src.scheduler.frame_clock')
local scheduler_mod = require('src.scheduler.scheduler')
local app_mod = require('player.src.ambients')
local ambient_mod = require('src.widgets.ambient')
local theme_mod = require 'src.material.theme'
local actions_mod = require('player.src.actions')
local visibility_mod = require('src.widgets.visibility')
local player_context = require('player.src.context')
local main_layout = require('player.src.composition')
local navigation_mod = require('src.widgets.navigation')

local Constraints = constraints_mod.Constraints
local RenderOwner = render_owner.RenderOwner
local WidgetBinding = binding_mod.WidgetBinding
local Text = basic_widgets.Text
local Button = basic_widgets.Button
local GestureDetector = basic_widgets.GestureDetector
local Column = layout_widgets.Column
local StatelessWidget = widget_mod.StatelessWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local WidgetsApp = app_mod.PlayerApp
local DefaultApp = require('player.src.app').DefaultApp
local Main = require('player.src.app').Main
local ThemeData = theme_mod.ThemeData
local DisplaySnapshot = ambient_mod.DisplaySnapshot
local HostActions = actions_mod.HostActions
local SlotWrap = slot_mod.SlotWrap
local ContributionRegistry = slot_mod.ContributionRegistry
local CompositionAssembler = slot_mod.CompositionAssembler
local Navigator = navigation_mod.Navigator
local AutoHide = require('player.src.auto_hide').AutoHide
local AutoHideController = require('player.src.auto_hide').AutoHideController
local PlayerStore = player_context.PlayerStore
local PlayerScope = player_context.PlayerScope
local Timeline = player_widgets.Timeline
local FrameClock = frame_clock_mod.FrameClock
local Scheduler = scheduler_mod.Scheduler

---@class FixedLayout: TextLayout
---@overload fun(): self
local FixedLayout = std.class.new('FixedLayout', text_layout.TextLayout)
function FixedLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(FixedLayout())

---@class ManualClock: FrameClock
---@field time    number
---@field pending boolean
---@overload fun(): self
local ManualClock = std.class.new('ManualClock', FrameClock)
function ManualClock:__init()
    self.time = 0
    self.pending = false
end
function ManualClock:now()
    return self.time
end
function ManualClock:request_frame()
    self.pending = true
end
function ManualClock:tick(dt)
    self.time = self.time + dt
    if self.pending then
        self.pending = false
        self:_emit()
    end
end

local function mount(widget, scheduler)
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(widget, owner, scheduler)
    owner:set_viewport(Constraints.tight(300, 180))
    owner:layout()
    return owner, binding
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

local function find_widget_instance(element, widget)
    if element == nil then
        return nil
    end
    if element.widget == widget then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_widget_instance(child, widget)
        if found then
            return found
        end
    end
    return nil
end

local function count_widget_elements(element, widget_class)
    if element == nil then
        return 0
    end
    local count = element.widget and element.widget.__class == widget_class and 1 or 0
    for _, child in ipairs(element:element_children()) do
        count = count + count_widget_elements(child, widget_class)
    end
    return count
end

local function collect_slot_ids(widget, ids)
    if widget.__class == SlotWrap then
        ids[widget.spec.id] = (ids[widget.spec.id] or 0) + 1
    end
    if type(widget.child_widgets) ~= 'function' then
        return
    end
    for _, child in ipairs(widget:child_widgets()) do
        collect_slot_ids(child, ids)
    end
end

F.section('main layout: DefaultApp composition')

F.test('the entry point builds one DefaultApp without the old grid contract', function ()
    local root = main_layout.build_app()
    F.eq(root.__class, DefaultApp, 'DefaultApp is the content root')
    F.ok(main_layout.SLOT == nil, 'old nine-region SLOT table is removed')
    F.eq(#root:child_widgets(), 3, 'main, extension and window layer are explicit children')
end)

F.test('composition inputs survive assembly and reach the mounted AutoHide policy', function ()
    local source = main_layout.build_app_description()
    local assembled = CompositionAssembler():assemble(source)
    F.eq(assembled.main.scale, 1.5, 'composition Main scale survives assembly')
    F.eq(assembled.auto_hide_bottom_hover, true, 'composition bottom policy survives assembly')
    F.eq(assembled.auto_hide_top_hover, true, 'composition top policy survives assembly')
    F.eq(assembled.auto_hide_hover_zone, 175, 'composition bottom zone survives assembly')
    F.eq(assembled.auto_hide_top_hover_zone, 40, 'composition top zone survives assembly')
    F.eq(assembled.auto_hide_fade_duration, 0.15, 'composition fade survives assembly')
    F.eq(assembled.auto_hide_controller, source.auto_hide_controller, 'controller identity survives assembly')
    local owner, binding = mount(WidgetsApp({ child = assembled }))
    local hide = find_widget_element(binding.root_element, AutoHide)
    F.ok(hide ~= nil, 'assembled Main owns AutoHide')
    if hide ~= nil then
        F.eq(hide.widget.bottom_hover, true, 'mounted policy reads explicit bottom flag')
        F.eq(hide.widget.top_hover, true, 'mounted policy reads explicit top flag')
        F.eq(hide.widget.hover_zone, 262.5, 'bottom wake zone uses composition scale')
        F.eq(hide.widget.top_hover_zone, 60, 'top wake zone uses composition scale')
    end
    binding:dispose()
end)

F.test('assembly retains explicit disabled and zero AutoHide options', function ()
    local controller = AutoHideController()
    local source = DefaultApp({
        main = Main({ scale = 2.5 }),
        scale = 0.75,
        title = 'configured',
        auto_hide_enabled = false,
        auto_hide_timeout = 0,
        auto_hide_fade_duration = 0,
        auto_hide_bottom_hover = true,
        auto_hide_hover_zone = 123,
        auto_hide_top_hover = true,
        auto_hide_top_hover_enabled = false,
        auto_hide_top_hover_zone = 17,
        auto_hide_controller = controller
    })
    local result = CompositionAssembler():assemble(source)
    F.eq(result.title, 'configured', 'title retained')
    F.eq(result.scale, 0.75, 'app scale retained separately from Main')
    F.eq(result.main.scale, 2.5, 'Main scale retained')
    F.eq(result.auto_hide_enabled, false, 'explicit disabled retained')
    F.eq(result.auto_hide_timeout, 0, 'zero timeout retained')
    F.eq(result.auto_hide_fade_duration, 0, 'zero fade retained')
    F.eq(result.auto_hide_hover_zone, 123, 'custom bottom zone retained')
    F.eq(result.auto_hide_top_hover_zone, 17, 'custom top zone retained')
    F.eq(result.auto_hide_top_hover_enabled, false, 'explicit top policy disable retained')
    F.eq(result.auto_hide_controller, controller, 'provided controller retained')
end)

F.test('the production description exposes one Extension content boundary', function ()
    local ids = {}
    collect_slot_ids(main_layout.build_app_description(), ids)
    F.eq(ids['app.extension'], 1, 'one extension slot is declared')
    F.eq(ids['player.controls.left'], 1, 'one append-only left button slot is declared')
    F.eq(ids['player.controls.right'], 1, 'one append-only right button slot is declared')
    F.eq(ids['player.controls.extension_popup'], 1, 'one append-only extension popup slot is declared')
    F.eq(ids['app.window_layer'], 1, 'one controlled window content slot is declared')
    local count = 0
    for _ in pairs(ids) do
        count = count + 1
    end
    F.eq(count, 5, 'no shell or root replacement slots are declared')

    ---@class ExtensionBoundary: StatelessWidget
    ---@overload fun(key: any?): self
    local Extension = std.class.new('ExtensionBoundary', StatelessWidget)
    function Extension:build()
        return Text('extension-boundary')
    end

    local registry = ContributionRegistry()
    for _, id in ipairs({
        'top_left',
        'top',
        'top_right',
        'left',
        'middle',
        'right',
        'bottom_left',
        'bottom',
        'bottom_right'
    }) do
        registry:add(id, Text('old-grid'), { op = 'set' }, 'old-grid')
    end
    registry:add('app.extension', Extension(), { op = 'set' }, 'extension')

    local assembler = CompositionAssembler(registry:seal())
    local root = assembler:assemble(main_layout.build_app_description())
    F.eq(#assembler.diagnostics, 9, 'all old grid ids are rejected')
    local _, binding = mount(root)
    F.eq(count_widget_elements(binding.root_element, Extension), 1, 'extension content has one mounted owner')
end)

F.test('WindowLayer is empty and has no built-in Navigator', function ()
    local root = main_layout.build_app()
    local _, binding = mount(root)
    local navigator = find_widget_element(binding.root_element, Navigator)
    F.eq(navigator, nil, 'navigation belongs to injected extension content')
end)

F.test('WidgetsApp exposes stable theme, display, text and action ambients', function ()
    ---@class AmbientReader: StatelessWidget
    ---@overload fun(key: any?): self
    local Reader = std.class.new('AmbientReader', StatelessWidget)
    function Reader:build(context)
        local theme = theme_mod.Theme.of(context)
        local display = ambient_mod.DisplayScope.of(context)
        local style = ambient_mod.DefaultTextStyle.of(context)
        local actions = HostActions.maybe_of(context)
        return Text(
            string.format(
                '%g/%g/%g/%s', theme.data.scale, display.snapshot.width, style.style.font_size,
                actions and 'actions' or 'no-actions'
            )
        )
    end

    local owner = mount(WidgetsApp({
            theme = ThemeData({ scale = 1.25 }),
            display = DisplaySnapshot({ width = 300, height = 180, initialized = true }),
            actions = HostActions({ play_pause = function () end }),
            child = Reader()
        }))
    F.eq(owner.root.paragraph.text, '1.25/300/14/actions', 'ambient values reach descendants')
end)

---@class ProbeState: State
---@field mounts   integer
---@field disposed boolean
---@overload fun(): self
local ProbeState = std.class.new('ProbeState', State)
function ProbeState:init_state()
    self.mounts = (self.mounts or 0) + 1
    self.disposed = false
end
function ProbeState:dispose()
    self.disposed = true
end
function ProbeState:build()
    return Text('extension-state')
end

---@class Probe: StatefulWidget
---@overload fun(key: any?): self
local Probe = std.class.new('Probe', StatefulWidget)
function Probe:create_state()
    return ProbeState()
end

F.test('hiding Main keeps the Extension entry mounted and rendered', function ()
    local registry = ContributionRegistry()
    registry:add('app.extension', Probe(), { op = 'set' }, 'probe')
    local root = CompositionAssembler(registry:seal()):assemble(main_layout.build_app_description())
    local owner, binding = mount(root)
    local default_element = find_widget_element(binding.root_element, DefaultApp)
    F.ok(default_element ~= nil, 'DefaultApp element is mounted')
    if default_element == nil then
        return
    end
    local extension_element = find_widget_element(binding.root_element, Probe)
    F.ok(extension_element ~= nil, 'Extension element is mounted')
    if extension_element == nil then
        return
    end
    local extension_state = extension_element.state
    default_element.state:hide_main()
    binding:flush_build()
    owner:layout()
    F.ok(extension_state:is_mounted(), 'Extension State survives Main visibility changes')
    F.ok(not extension_state.disposed, 'Extension State is not disposed')
    F.eq(owner.root ~= nil, true, 'single logical render root remains')
end)

F.test('Main has a configurable uniform scale and explicit player actions', function ()
    local called = 0
    local actions = HostActions({ play_pause = function () called = called + 1 end })
    local owner = mount(WidgetsApp({
            theme = ThemeData({ scale = 1.1 }),
            actions = actions,
            child = Main({ title = 'Player' })
        }))
    F.ok(owner.root ~= nil, 'Main produces a render tree')
    F.ok(owner.root.size.width == 300 and owner.root.size.height == 180, 'Main fills the viewport')
    actions:play_pause()
    F.eq(called, 1, 'actions are explicit callbacks')
end)

F.test('production player entry uses the ModernX default 1.5 scale', function ()
    local root = main_layout.build_app()
    local _, binding = mount(root)
    local main = find_widget_element(binding.root_element, Main)
    F.ok(main ~= nil, 'production entry mounts Main')
    if main then
        F.eq(main.widget.scale, 1.5, 'production Main uses the ModernX scale')
    end
end)

F.test('Main maps PlayerSnapshot time values into an interactive seek bar', function ()
    local sought
    local actions = HostActions({
        seek_to = function (seconds)
            sought = seconds
        end
    })
    local store = PlayerStore({
        media_title = 'Episode 7',
        time_pos = 25,
        duration = 100,
        percent_pos = 25,
        pause = true
    })
    local owner, binding = mount(WidgetsApp({
            actions = actions,
            child = PlayerScope({ store = store, child = Main() })
        }))
    local progress = find_widget_element(binding.root_element, Timeline)
    F.ok(progress ~= nil, 'Main mounts the Timeline')
    if progress == nil then
        return
    end
    F.close(progress.widget.progress, 0.25, 'snapshot percent reaches progress')
    F.eq(progress.widget.on_seek ~= nil, true, 'progress bar has a seek callback')
    actions:seek_to(75)
    F.eq(sought, 75, 'Main uses the explicit absolute seek action')
    F.ok(owner.root ~= nil, 'player shell keeps one render root')
end)

F.test('Main updates time and media fields across Store replacement without losing time State', function ()
    local app_source = require 'player.src.app'
    local layout_class = require('player.src.layout').PlayerLayout
    local text_display = require('player.src.text_controls').PlayerTimeDisplay
    local store = PlayerStore({
        time_pos = 10,
        percent_pos = 10,
        duration = 100,
        pause = false,
        media_title = 'Initial',
        idle_active = false
    })
    local calls = {}
    local actions = HostActions({
        seek_to = function (seconds)
            calls[#calls + 1] = { 'seek', seconds }
        end,
        set_pause = function (paused)
            calls[#calls + 1] = { 'pause', paused }
        end
    })
    local owner, binding = mount(WidgetsApp({
            actions = actions,
            child = PlayerScope({ store = store, child = app_source.DefaultApp({ auto_hide_enabled = false }) })
        }))
    local timeline = find_widget_element(binding.root_element, Timeline)
    local display = find_widget_element(binding.root_element, text_display)
    local display_state = display.state
    store:replace(store:get():copy({ time_pos = 25, percent_pos = 25 }))
    binding:flush_build()
    owner:layout()
    F.close(timeline.widget.progress, 0.25, 'local progress receives percent')
    F.eq(display.state.selected, 25, 'local time State receives position')
    local label = find_widget_element(display, require('src.widgets.hover_text').HoverText)
    F.contains(label.widget.text, '25', 'time label renders the selected position')
    F.eq(display.state, display_state, 'time toggle State survives')
    store:replace(store:get():copy({ media_title = 'Next', duration = 200, pause = true }))
    binding:flush_build()
    owner:layout()
    F.eq(find_widget_element(binding.root_element, layout_class).widget.title, 'Next', 'metadata is current')
    local current_seek = timeline.widget.on_seek
    current_seek(0.5, 'start', 'exact')
    current_seek(0.6, 'update', 'exact')
    current_seek(0.6, 'end', 'exact')
    F.eq(calls[1][2], 100, 'new duration reaches new interaction')
    F.eq(#calls, 3, 'initially paused seek never acquires playback pause')
    binding:dispose()
    F.eq(#store._subscriptions, 0, 'all local subscriptions detach')
end)

F.test('seek dragging pauses once, deduplicates motion and restores playback', function ()
    local calls = {}
    local actions = HostActions({
        seek_to = function (seconds, mode)
            calls[#calls + 1] = { 'seek', seconds, mode }
        end,
        set_pause = function (paused)
            calls[#calls + 1] = { 'pause', paused }
        end
    })
    local store = PlayerStore({
        time_pos = 10,
        duration = 100,
        percent_pos = 10,
        pause = false
    })
    local owner, binding = mount(WidgetsApp({
            actions = actions,
            child = PlayerScope({ store = store, child = Main() })
        }))
    local progress = find_widget_element(binding.root_element, Timeline)
    F.ok(progress ~= nil, 'seek bar is mounted for the state machine')
    if progress == nil then
        return
    end
    local offset = progress.render_object.parent_data.offset
    local y = offset.y + 8
    owner:dispatch_pointer('down', geometry.Offset(offset.x + 123, y), 'left')
    owner:dispatch_pointer('move', geometry.Offset(offset.x + 200, y))
    owner:dispatch_pointer('move', geometry.Offset(offset.x + 200, y))
    owner:dispatch_pointer('up', geometry.Offset(offset.x + 200, y), 'left')
    F.eq(calls[1][1], 'seek', 'press seeks without changing playback')
    F.eq(calls[2][1], 'pause', 'actual movement pauses before the next seek')
    F.eq(calls[2][2], true, 'drag pause is explicit')
    F.eq(calls[3][1], 'seek', 'changed motion seeks')
    F.eq(calls[4][1], 'seek', 'release sends the final seek')
    F.eq(calls[5][1], 'pause', 'release restores playback')
    F.eq(calls[5][2], false, 'playback restoration is explicit')
end)

F.test('soft-repeat fires on frame ticks and stops on release', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local clicks = 0
    local owner = mount(Button({
            label = 'Jump',
            soft_repeat = true,
            on_click = function ()
                clicks = clicks + 1
            end
        }), scheduler)
    owner:dispatch_pointer('down', geometry.Offset(5, 5), 'left')
    F.eq(clicks, 1, 'soft-repeat action fires on button down')
    for _ = 1, 14 do
        clock:tick(1 / 60)
    end
    F.eq(clicks, 1, 'soft-repeat waits for the hold threshold')
    clock:tick(1 / 60)
    F.eq(clicks, 2, 'soft-repeat fires at the threshold')
    for _ = 1, 5 do
        clock:tick(1 / 60)
    end
    F.eq(clicks, 3, 'soft-repeat repeats every five frame ticks')
    owner:dispatch_pointer('up', geometry.Offset(5, 5), 'left')
    for _ = 1, 10 do
        clock:tick(1 / 60)
    end
    F.eq(clicks, 3, 'release stops soft-repeat')
    scheduler:dispose()
end)

F.test('Main top bar follows window state while bottom controls remain mounted', function ()
    local store = PlayerStore({ fullscreen = false, border = true, title_bar = true })
    local top = Text('top-only')
    local bottom = Text('bottom-only')
    local _, binding = mount(WidgetsApp({
            child = PlayerScope({
                store = store,
                child = Main({ title_bar = top, bottom = bottom })
            })
        }))
    F.ok(find_widget_instance(binding.root_element, top) == nil, 'normal bordered window hides the top bar')
    F.ok(find_widget_instance(binding.root_element, bottom) ~= nil, 'normal bordered window keeps bottom controls')

    store:replace({ fullscreen = true, border = true, title_bar = true })
    binding:flush_build()
    F.ok(find_widget_instance(binding.root_element, top) ~= nil, 'fullscreen window shows the top bar')
end)

F.test('AutoHide uses the frame clock and activity restores Main visibility', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    mount(AutoHide({ controller = controller, timeout = 0.5, child = Text('main') }), scheduler)
    F.ok(controller.visible, 'AutoHide starts visible')
    clock:tick(0.1)
    clock:tick(0.5)
    F.ok(not controller.visible, 'timeout hides the entry')
    controller:activity()
    F.ok(controller.visible, 'activity restores the entry')
    scheduler:dispose()
end)

F.test('AutoHide fades through opacity while retaining input until completion', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local owner, binding = mount(AutoHide({
            controller = controller,
            timeout = 0,
            fade_duration = 0.2,
            child = GestureDetector(Text('main'), {
                on_tap = function () end
            })
        }), scheduler)
    local render_opacity = owner.root
    local state = binding.root_element.state
    owner:flush_prepare()
    owner:paint(require('src.backends.record').RecordCanvas())

    F.ok(not render_opacity.hidden, 'AutoHide starts unhidden')
    F.close(render_opacity.opacity, 1, 'AutoHide starts opaque')
    F.ok(#owner:pointer_regions() > 0, 'visible Main contributes pointer regions')

    controller:hide()
    F.ok(not render_opacity.hidden, 'fade-out keeps Main painted initially')
    clock:tick(0)
    clock:tick(0.1)
    F.close(render_opacity.opacity, 0.5, 'fade-out samples at half duration')
    F.ok(not render_opacity.hidden, 'fade-out keeps Main interactive')
    F.ok(#owner:pointer_regions() > 0, 'fade-out retains pointer regions')
    clock:tick(0.1)
    F.close(render_opacity.opacity, 0, 'fade-out reaches transparent')
    F.ok(render_opacity.hidden, 'completed fade-out hides the render object')
    F.eq(#owner:pointer_regions(), 0, 'completed fade-out removes pointer regions')
    F.ok(state:is_mounted(), 'maintained AutoHide state remains mounted')

    controller:show()
    F.ok(not render_opacity.hidden, 'fade-in enables the render object first')
    F.close(render_opacity.opacity, 0, 'fade-in starts transparent')
    clock:tick(0)
    clock:tick(0.1)
    F.close(render_opacity.opacity, 0.5, 'fade-in samples at half duration')
    clock:tick(0.1)
    F.close(render_opacity.opacity, 1, 'fade-in reaches opaque')
    F.ok(#owner:pointer_regions() > 0, 'completed fade-in restores pointer regions')
    scheduler:dispose()
end)

F.test('AutoHide validates the top hover zone', function ()
    F.raises(function ()
        AutoHide({ top_hover_zone = -1 })
    end, 'AutoHide.top_hover_zone', 'negative top hover zone is rejected')
    F.raises(function ()
        AutoHide({ top_hover_zone = math.huge })
    end, 'AutoHide.top_hover_zone', 'infinite top hover zone is rejected')
    F.raises(function ()
        AutoHide({ fade_duration = -1 })
    end, 'AutoHide.fade_duration', 'negative fade duration is rejected')
    F.raises(function ()
        ---@diagnostic disable-next-line: param-type-mismatch
        AutoHide({ top_hover_enabled = 'yes' })
    end, 'AutoHide.top_hover_enabled', 'top hover policy must be boolean')
end)

F.test('tooltip cleanup starts before the AutoHide fade removes input', function ()
    local tooltip_mod = require('player.src.tooltip')
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local cleared, requested = 0, 0
    local owner, binding = mount(AutoHide({
            controller = controller,
            timeout = 0,
            fade_duration = 0.2,
            child = tooltip_mod.PlayerTooltip({
                child = GestureDetector(Text('seek'), { on_tap = function () end }),
                follow_pointer = true,
                text = '00:10',
                on_hover_point = function () requested = requested + 1 end,
                on_hover_leave = function () cleared = cleared + 1 end
            })
        }), scheduler)
    owner:dispatch_pointer('move', geometry.Offset(10, 5))
    F.eq(requested, 1, 'hover opens the preview')
    controller:hide()
    F.eq(cleared, 1, 'fade start clears the preview immediately')
    F.ok(not owner.root.hidden, 'the Main fade still retains input initially')
    owner:dispatch_pointer('move', geometry.Offset(11, 5))
    F.eq(requested, 1, 'fade-out does not recreate the external image')
    clock:tick(0)
    clock:tick(0.2)
    F.ok(owner.root.hidden, 'fade completes normally')
    F.eq(cleared, 1, 'fade completion does not duplicate preview cleanup')
    binding:dispose()
    scheduler:dispose()
end)

F.test('fixed player tooltip resumes inside its retained hitbox after AutoHide', function ()
    local tooltip_mod = require 'player.src.tooltip'
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local owner, binding = mount(AutoHide({
            controller = controller,
            timeout = 0.1,
            fade_duration = 0.2,
            child = tooltip_mod.PlayerTooltip({
                child = GestureDetector(Text('button'), { on_tap = function () end }),
                text = 'hint'
            })
        }), scheduler)
    local state = find_widget_element(binding.root_element, tooltip_mod.PlayerTooltip).state
    owner:dispatch_pointer('move', geometry.Offset(10, 5))
    F.ok(state.hovered, 'button tooltip initially hovers')
    clock:tick(0)
    clock:tick(0.1)
    F.ok(not state.hovered, 'inactivity clears tooltip at fade start')
    clock:tick(0)
    clock:tick(0.2)
    F.ok(owner.root.hidden, 'inactivity hides the retained hitbox')
    controller:activity()
    binding:flush_build()
    owner:layout()
    F.ok(not state.hovered, 'reveal waits for real movement')
    owner:dispatch_pointer('move', geometry.Offset(11, 5))
    F.ok(state.hovered, 'movement inside the same button restores tooltip')
    clock:tick(0)
    clock:tick(0.05)
    local canvas = require('src.backends.record').RecordCanvas()
    owner:flush_prepare()
    owner:paint(canvas)
    local visible = false
    for _, op in ipairs(canvas.ops) do
        if op.name == 'draw_text' and op[1].text == 'hint' then
            visible = true
        end
    end
    F.ok(visible, 'restored tooltip paints during reveal')
    binding:dispose()
    scheduler:dispose()
end)

F.test('retained tooltip follows AutoHide controller replacement and nested hiding', function ()
    local tooltip_mod = require('player.src.tooltip')
    local outer = AutoHideController()
    local inner = AutoHideController()
    local replacement = AutoHideController(false)
    local cleared, requested = 0, 0
    local tooltip = tooltip_mod.PlayerTooltip({
        child = Text('seek'),
        text = '00:10',
        follow_pointer = true,
        on_hover_point = function () requested = requested + 1 end,
        on_hover_leave = function () cleared = cleared + 1 end
    })
    local function description(controller)
        return AutoHide({
            controller = controller,
            timeout = 0,
            fade_duration = 0,
            child = AutoHide({ controller = inner, timeout = 0, fade_duration = 0, child = tooltip })
        })
    end
    local owner, binding = mount(description(outer))
    owner:dispatch_pointer('move', geometry.Offset(10, 5))
    F.eq(requested, 1, 'nested visible tooltip requests the preview')
    binding:set_root_widget(description(replacement))
    binding:flush_build()
    owner:layout()
    F.eq(cleared, 1, 'hidden replacement controller clears the retained preview')
    local state = find_widget_element(binding.root_element, tooltip_mod.PlayerTooltip).state
    F.ok(not state:_hover_allowed(), 'outer hidden policy suppresses the nested tooltip')
    inner:hide()
    inner:show()
    F.ok(not state:_hover_allowed(), 'showing the inner controller cannot bypass the hidden outer')
    replacement:show()
    binding:flush_build()
    owner:layout()
    owner:dispatch_pointer('move', geometry.Offset(11, 5))
    F.eq(requested, 2, 'showing both boundaries allows the next real hover')
    outer:hide()
    F.eq(cleared, 1, 'the replaced controller no longer affects the tooltip')
    binding:dispose()
    F.eq(cleared, 2, 'active preview clears on disposal')
end)

F.test('AutoHide keeps top hover opt-in', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    mount(AutoHide({
            controller = controller,
            bottom_hover = true,
            top_hover = false,
            child = Text('main')
        }), scheduler)
    controller:hide()
    controller:activity(10, 10, geometry.Rect(0, 0, 1280, 720))
    F.ok(not controller.visible, 'top activity does not reveal when top hover is disabled')
    scheduler:dispose()
end)

---@class ModalProbeState: State
---@overload fun(): self
local ModalProbeState = std.class.new('ModalProbeState', State)
function ModalProbeState:keep_auto_hide_visible()
    return true
end
function ModalProbeState:build()
    return Text('modal')
end

---@class ModalProbe: StatefulWidget
---@overload fun(key: any?): self
local ModalProbe = std.class.new('ModalProbe', StatefulWidget)
function ModalProbe:create_state()
    return ModalProbeState()
end

F.test('AutoHide keeps a modal child visible past the timeout', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local owner = mount(AutoHide({
            controller = controller,
            timeout = 0.1,
            fade_duration = 0,
            child = ModalProbe()
        }), scheduler)
    clock:tick(0.2)
    F.ok(controller.visible, 'modal child prevents timeout hide')
    F.ok(not owner.root.hidden, 'modal child remains visible')
    scheduler:dispose()
end)

F.test('AutoHide reads current visibility requests after content replacement', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local owner, binding = mount(AutoHide({
            controller = controller,
            timeout = 0.1,
            fade_duration = 0,
            child = ModalProbe()
        }), scheduler)
    local element = find_widget_element(binding.root_element, AutoHide)
    local state = element.state
    F.ok(state:_child_requests_visibility(), 'initial modal requests visibility')
    local modal = find_widget_element(binding.root_element, ModalProbe)
    modal.state.keep_auto_hide_visible = function ()
        return false
    end
    F.ok(not state:_child_requests_visibility(), 'live false request is not cached as true')
    binding:set_root_widget(AutoHide({ controller = controller, timeout = 0, child = Text('new') }))
    F.ok(not state:_child_requests_visibility(), 'removed modal cannot keep visibility')
    binding:dispose()
    scheduler:dispose()
end)

F.test('AutoHide drops non-maintained content only after fade completion', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local owner, binding = mount(AutoHide({
            controller = controller,
            timeout = 0,
            fade_duration = 0.2,
            maintain_state = false,
            child = Text('main')
        }), scheduler)
    controller:hide()
    clock:tick(0)
    clock:tick(0.2)
    F.ok(owner.root ~= nil, 'fade completion waits for the build pass')
    binding:flush_build()
    F.ok(owner.root == nil, 'non-maintained content is removed after fade')
    controller:show()
    binding:flush_build()
    F.ok(owner.root ~= nil, 'show rebuilds non-maintained content')
    F.close(owner.root.opacity, 0, 'rebuilt content starts transparent')
    clock:tick(0)
    clock:tick(0.2)
    F.close(owner.root.opacity, 1, 'rebuilt content fades in')
    scheduler:dispose()
end)

F.test('AutoHide disposes fade listeners and tickers with the State', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local owner, binding = mount(AutoHide({
            controller = controller,
            timeout = 0,
            fade_duration = 0.2,
            child = Text('main')
        }), scheduler)
    local state = binding.root_element.state
    controller:hide()
    clock:tick(0)
    local fade_controller = state._fade_controller
    F.ok(fade_controller ~= nil and fade_controller:is_animating(), 'fade controller is active before disposal')
    binding:dispose()
    F.ok(fade_controller._disposed, 'fade controller is disposed with the State')
    F.ok(next(scheduler._transient) == nil, 'fade ticker is removed from the Scheduler')
    clock:tick(0.2)
    F.ok(owner.root == nil, 'disposed tree has no render root')
    scheduler:dispose()
end)

F.test('DefaultApp narrows snapshot dependencies for progress, cache ranges and time labels', function ()
    local app_source = require('player.src.app')
    local text_controls = require('player.src.text_controls')
    local player_theme_mod = require('player.src.theme')
    local store = PlayerStore({
        media_title = 'Narrowing Probe',
        time_pos = 12.1,
        percent_pos = 12.1,
        playtime_remaining = 87.9,
        duration = 100,
        pause = false,
        fullscreen = false,
        border = true,
        title_bar = true,
        cache_state = { ['seekable-ranges'] = { { start = 0, ['end'] = 30 } } }
    })
    local shell_builds, auto_hide_builds, time_builds = 0, 0, 0
    local layout = require('player.src.layout').PlayerLayout
    local original_build = layout.build
    local layout_builds = 0
    ---@param self    elxosc.player.PlayerLayout
    ---@param context elxosc.BuildContext
    layout.build = function (self, context)
        layout_builds = layout_builds + 1
        return original_build(self, context)
    end
    local orig_shell = app_source.Main._build_shell
    local auto_hide_state_cls = AutoHide({ child = Text('x') }):create_state().__class
    local orig_auto_hide_build = auto_hide_state_cls.build
    local time_display_state_cls = text_controls.PlayerTimeDisplay({
        toggle_mode = 'milliseconds',
        style = require('src.text.text_style').TextStyle({ font_size = 14 }),
        alignment = geometry.Offset(0, 0.5)
    }):create_state().__class
    local orig_time_build = time_display_state_cls.build

    ---@param main_widget elxosc.player.Main
    ---@param context     elxosc.BuildContext
    ---@param snapshot    elxosc.player.PlayerSnapshot?
    app_source.Main._build_shell = function (main_widget, context, snapshot)
        shell_builds = shell_builds + 1
        return orig_shell(main_widget, context, snapshot)
    end
    auto_hide_state_cls.build = function (self, context)
        auto_hide_builds = auto_hide_builds + 1
        return orig_auto_hide_build(self, context)
    end
    time_display_state_cls.build = function (self, context)
        time_builds = time_builds + 1
        return orig_time_build(self, context)
    end

    local ok, err = pcall(function ()
        local owner, binding = mount(WidgetsApp({
                player_theme = player_theme_mod.PlayerThemeData({
                    persistent_progress = true,
                    persistent_buffer = true
                }),
                child = PlayerScope({
                    store = store,
                    child = app_source.DefaultApp({ auto_hide_enabled = true })
                })
            }))
        local auto_hide_el = find_widget_element(binding.root_element, AutoHide)
        F.eq(auto_hide_el.widget.top_hover_enabled, false, 'framed window starts with top hover disabled')
        shell_builds, auto_hide_builds, time_builds = 0, 0, 0
        layout_builds = 0

        -- Sub-second progress updates keep shell, AutoHide and integer time labels clean.
        store:replace(store:get():copy({ time_pos = 12.4, percent_pos = 12.4, playtime_remaining = 87.6 }))
        binding:flush_build()
        owner:layout()
        store:replace(store:get():copy({ time_pos = 12.8, percent_pos = 12.8, playtime_remaining = 87.2 }))
        binding:flush_build()
        owner:layout()
        F.eq(shell_builds, 0, 'progress updates do not rebuild Main shell')
        F.eq(auto_hide_builds, 0, 'progress updates do not rebuild AutoHide')
        F.eq(time_builds, 0, 'same-second progress updates skip time label rebuilds')

        -- Cache range updates rebuild only the timeline consumers, never Main shell or AutoHide.
        store:replace(store:get():copy({
                buffered_duration = 50,
                cache_state = { ['seekable-ranges'] = { { start = 0, ['end'] = 60 } } }
            }))
        binding:flush_build()
        owner:layout()
        F.eq(shell_builds, 0, 'cache_state updates do not rebuild Main shell')
        F.eq(auto_hide_builds, 0, 'cache_state updates do not rebuild AutoHide')
        local seekbar = find_widget_element(binding.root_element, Timeline)
        F.ok(seekbar ~= nil, 'seekbar remains mounted after cache update')
        if seekbar then
            F.close(seekbar.widget.ranges[1]['end'], 0.6, 'seekbar receives updated cache range')
        end

        -- Crossing a second boundary rebuilds only the left time label while total duration stays constant.
        store:replace(store:get():copy({ time_pos = 13.1, percent_pos = 13.1, playtime_remaining = 86.9 }))
        binding:flush_build()
        owner:layout()
        F.eq(time_builds, 1, 'crossing a second rebuilds only the changed time label')
        F.eq(shell_builds, 0, 'crossing a second still keeps Main shell clean')
        F.eq(layout_builds, 0, 'progress and buffer updates never enter PlayerLayout or resolve geometry')

        -- Window fullscreen transition still updates AutoHide top_hover_enabled.
        store:replace(store:get():copy({ fullscreen = true }))
        binding:flush_build()
        owner:layout()
        auto_hide_el = find_widget_element(binding.root_element, AutoHide)
        F.eq(auto_hide_builds, 1, 'fullscreen toggle rebuilds AutoHide once')
        F.eq(layout_builds, 1, 'changed window controls resolve the layout once')
        F.eq(auto_hide_el.widget.top_hover_enabled, true, 'fullscreen enables top hover zone')

        binding:dispose()
        F.eq(#store._subscriptions, 0, 'all subscriptions detach cleanly on dispose')
    end)

    app_source.Main._build_shell = orig_shell
    layout.build = original_build
    auto_hide_state_cls.build = orig_auto_hide_build
    time_display_state_cls.build = orig_time_build
    if not ok then
        error(err, 0)
    end
end)

F.test('DefaultApp top hover policy falls back cleanly with a manual store-free PlayerProvider', function ()
    local app_source = require('player.src.app')
    local PlayerProvider = player_context.PlayerProvider
    local PlayerSnapshot = player_context.PlayerSnapshot
    local owner, binding = mount(WidgetsApp({
            child = PlayerProvider({
                snapshot = PlayerSnapshot({
                    fullscreen = false,
                    border = true,
                    title_bar = true,
                    duration = 100,
                    time_pos = 15,
                    percent_pos = 15,
                    cache_state = { ['seekable-ranges'] = { { start = 0, ['end'] = 50 } } }
                }),
                child = app_source.DefaultApp({ auto_hide_enabled = true })
            })
        }))
    local auto_hide_el = find_widget_element(binding.root_element, AutoHide)
    F.eq(auto_hide_el.widget.top_hover_enabled, false, 'manual provider computes framed top hover policy')
    local seekbar = find_widget_element(binding.root_element, Timeline)
    F.ok(seekbar ~= nil, 'manual provider mounts seekbar')
    if seekbar then
        F.close(seekbar.widget.progress, 0.15, 'manual provider supplies progress')
        F.close(seekbar.widget.ranges[1]['end'], 0.5, 'manual provider supplies cache ranges')
    end
    binding:set_root_widget(WidgetsApp({
            child = PlayerProvider({
                snapshot = PlayerSnapshot({
                    fullscreen = true,
                    border = true,
                    title_bar = true,
                    duration = 100,
                    time_pos = 25,
                    percent_pos = 25
                }),
                child = app_source.DefaultApp({ auto_hide_enabled = true })
            })
        }))
    binding:flush_build()
    owner:layout()
    auto_hide_el = find_widget_element(binding.root_element, AutoHide)
    F.eq(auto_hide_el.widget.top_hover_enabled, true, 'manual provider update toggles top hover policy')
    binding:dispose()
end)

F.test(
    'PlayerTheme.role, PlayerControlButton and PlayerControlBar share decoupled role styles and cell geometry',
    function ()
        local Color = require('src.foundation.color').Color
        local TextStyle = require('src.text.text_style').TextStyle
        local player_theme_mod = require 'player.src.theme'
        local PlayerTheme = player_theme_mod.PlayerTheme
        local PlayerThemeData = player_theme_mod.PlayerThemeData
        local ext_controls = require 'player.src.extension_controls'
        local PlayerControlButton = ext_controls.PlayerControlButton
        local PlayerControlBar = ext_controls.PlayerControlBar
        local PlayerTooltip = require('player.src.tooltip').PlayerTooltip
        local Offset = require('src.foundation.geometry').Offset
        local geometry_mod = require 'player.src.geometry'

        local custom_side = Color.rgba255(100, 220, 180)
        local custom_hover = Color.rgba255(255, 180, 60)
        local custom_tip = TextStyle({ font_size = 16, color = Color.rgba255(240, 240, 180), wrap = false })
        local theme_data = PlayerThemeData({
            side_button_color = custom_side,
            side_button_size = 26,
            side_button_cell_size = 28,
            side_button_spacing = 12,
            hover_color = custom_hover,
            tooltip_style = custom_tip
        })

        local side_role = theme_data:role('side')
        local middle_role = theme_data:role('middle')
        local play_role = theme_data:role('play')
        local window_role = theme_data:role('window')
        F.eq(side_role.icon_color, custom_side, 'side role uses side_button_color')
        F.eq(side_role.cell_width, 28, 'side role uses side_button_cell_size')
        F.eq(side_role.spacing, 12, 'side role uses side_button_spacing')
        F.eq(middle_role.cell_width, 30, 'middle role is independent of side')
        F.eq(play_role.cell_width, 45, 'play role is independent of side')
        F.eq(window_role.style.hover_scale, 1, 'window role disables hover_scale')
        ---@type any
        local bad_role = 'unknown'
        F.raises(function () theme_data:role(bad_role) end, 'PlayerTheme.role', 'invalid role rejected')

        -- geometry_for uses matching cell_size and spacing for extension bars
        local layout_geo = geometry_mod.geometry_for('original', 1280, 720, {
            side_button_cell_size = 28,
            side_button_spacing = 12,
            right_control_count = 2
        })
        F.eq(layout_geo.right.right_controls:width(), 28 + 40, 'geometry right bar width matches cell + step')
        F.eq(layout_geo.right.right_controls:height(), 28, 'geometry right bar height matches cell')

        local right_clicks, wheels = 0, 0
        local owner, binding = mount(WidgetsApp({
                child = PlayerTheme({
                    data = theme_data,
                    child = PlayerControlBar({
                        children = {
                            PlayerControlButton({
                                icon = 'settings',
                                tooltip = 'Extension Action',
                                on_click = function () end,
                                on_right_click = function () right_clicks = right_clicks + 1 end,
                                on_wheel = function (delta) wheels = wheels + delta end
                            }),
                            PlayerControlButton({
                                icon = 'info',
                                enabled = false,
                                disabled_tooltip = 'Currently Disabled'
                            })
                        }
                    })
                })
            }))
        local tip_el = find_widget_element(binding.root_element, PlayerTooltip)
        F.ok(tip_el ~= nil, 'PlayerControlButton wraps tooltip automatically without coordinates')
        F.eq(tip_el.widget.text, 'Extension Action', 'tooltip text forwarded')
        F.eq(tip_el.widget.style, custom_tip, 'tooltip inherits PlayerThemeData.tooltip_style')

        -- Verify right-click and wheel forwarding on first button
        local regions = owner:pointer_regions()
        F.ok(#regions > 0, 'extension button registers pointer region')
        local hit = regions[1].rect
        local center = Offset((hit.left + hit.right) / 2, (hit.top + hit.bottom) / 2)
        owner:dispatch_pointer('down', center, 'right')
        owner:dispatch_pointer('up', center, 'right')
        owner:dispatch_pointer('wheel', center, 1)
        F.eq(right_clicks, 1, 'PlayerControlButton forwards on_right_click')
        F.eq(wheels, 1, 'PlayerControlButton forwards on_wheel')
        F.ok(find_widget_element(binding.root_element, PlayerControlButton) ~= nil, 'PlayerControlButton mounted')
        binding:dispose()
    end
)

F.test('idle_active keeps AutoHide behavior unchanged while idle logo and text stay visible', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local controller = AutoHideController()
    local store = PlayerStore({ idle_active = true, fullscreen = true })
    local owner, binding = mount(WidgetsApp({
            display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
            child = PlayerScope({
                store = store,
                child = DefaultApp({
                    auto_hide_controller = controller,
                    auto_hide_timeout = 0.5,
                    auto_hide_fade_duration = 0,
                    auto_hide_bottom_hover = true,
                    auto_hide_top_hover = true
                })
            })
        }), scheduler)
    local auto_hide = find_widget_element(binding.root_element, AutoHide)
    F.ok(auto_hide ~= nil and auto_hide.widget.enabled, 'idle_active preserves normal AutoHide policy')
    clock:tick(0.1)
    clock:tick(0.6)
    F.ok(not controller.visible, 'idle Main chrome times out just like playback')
    local ass = require('src.backends.ass_canvas').AssCanvas()
    owner:flush_prepare()
    owner:paint(ass)
    F.contains(ass:text(), 'Drop files or URLs here to play', 'idle welcome text stays visible after AutoHide')

    controller:activity(100, 700, geometry.Rect(0, 0, 1280, 720))
    F.ok(controller.visible, 'bottom-zone hover reveals Main chrome in idle state')
    controller:leave()
    F.ok(not controller.visible, 'leaving window hides Main chrome in idle state')
    ass:reset()
    owner:flush_prepare()
    owner:paint(ass)
    F.contains(ass:text(), 'Drop files or URLs here to play', 'idle welcome text stays visible after pointer leave')
    binding:dispose()
    scheduler:dispose()
end)

F.test('AutoHide stops an active fade when its controller is replaced mid-transition', function ()
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local first = AutoHideController()
    local second = AutoHideController(true)
    local _, binding = mount(AutoHide({
            controller = first,
            timeout = 0,
            fade_duration = 0.2,
            child = Text('main')
        }), scheduler)
    first:hide()
    clock:tick(0.05)
    clock:tick(0.05)
    local auto_hide = find_widget_element(binding.root_element, AutoHide)
    F.ok(auto_hide ~= nil and auto_hide.state.opacity < 1, 'fade-out begins on original controller')
    binding:set_root_widget(AutoHide({
            controller = second,
            timeout = 0,
            fade_duration = 0.2,
            child = Text('main')
        }))
    binding:flush_build()
    clock:tick(0.3)
    auto_hide = find_widget_element(binding.root_element, AutoHide)
    F.ok(
        auto_hide ~= nil and not auto_hide.state.hidden,
        'replacement visible controller does not get hidden by stale fade'
    )
    F.close(auto_hide.state.opacity, 1, 'replacement visible controller stays opaque')
    binding:dispose()
    scheduler:dispose()
end)
