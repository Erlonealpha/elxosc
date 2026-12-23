-- Tests for RenderAnchoredPosition, Popover, AutoHide keep-visible leases,
-- bottom right control ordering, and player.controls.extension_popup.

---@diagnostic disable: undefined-field, need-check-nil, inject-field
---@using elxosc
local F = require 'framework'
local std = require 'elxlibs.std'
local render = require 'render'
local widgets = require 'widgets'
local player = require 'player'
local geometry = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local key_event_mod = require 'src.foundation.key_event'
local frame_clock_mod = require 'src.scheduler.frame_clock'
local scheduler_mod = require 'src.scheduler.scheduler'
local anchored_render_mod = require 'src.render.anchored_position'
local popover_mod = require 'src.widgets.popover'
local render_owner_mod = require 'src.render.render_owner'
local binding_mod = require 'src.widgets.widgets_binding'
local overlay_mod = require 'src.widgets.overlay'
local record_canvas = require 'src.backends.record'
local text_layout = require 'src.text.text_layout'
local ass_text_layout = require 'src.backends.ass_text_layout'
local auto_hide_mod = require 'player.src.auto_hide'
local player_geo_mod = require 'player.src.geometry'
local ext_controls_mod = require 'player.src.extension_controls'
local composition_mod = require 'player.src.composition'
local define_session_mod = require 'define.src.session'
local define_slot_mod = require 'define.src.slot'
local player_ctx_mod = require 'player.src.context'
local actions_mod = require 'player.src.actions'
local config_mod = require 'config'
local config_scope_mod = require 'config.src.scope'
local player_config_schema = require 'player.src.config_schema'

local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Constraints = constraints_mod.Constraints
local KeyEvent = key_event_mod.KeyEvent
local FrameClock = frame_clock_mod.FrameClock
local Scheduler = scheduler_mod.Scheduler
local RenderOwner = render_owner_mod.RenderOwner
local WidgetsBinding = binding_mod.WidgetsBinding
local RecordCanvas = record_canvas.RecordCanvas
local RenderAnchoredPosition = anchored_render_mod.RenderAnchoredPosition
local AnchoredPosition = popover_mod.AnchoredPosition
local Popover = popover_mod.Popover
local PopoverController = popover_mod.PopoverController
local Overlay = overlay_mod.Overlay
local OverlayEntry = overlay_mod.OverlayEntry
local WidgetsApp = widgets.WidgetsApp
local DisplaySnapshot = widgets.DisplaySnapshot
local Stack = widgets.Stack
local Positioned = widgets.Positioned
local Container = widgets.Container
local LayoutScaleBox = widgets.LayoutScaleBox
local AutoHide = auto_hide_mod.AutoHide
local AutoHideController = auto_hide_mod.AutoHideController
local AutoHideScope = auto_hide_mod.AutoHideScope
local PlayerExtensionPopup = ext_controls_mod.PlayerExtensionPopup
local PlayerStore = player_ctx_mod.PlayerStore
local PlayerScope = player_ctx_mod.PlayerScope
local HostActions = actions_mod.HostActions
local HostActionsScope = actions_mod.HostActionsScope
local ConfigStore = config_mod.ConfigStore
local ConfigScope = config_scope_mod.ConfigScope

text_layout.set_default(ass_text_layout.AssTextLayout())

---@class test.ManualClock: FrameClock
---@field time    number
---@field pending boolean
---@overload fun(): self
local ManualClock = std.class.new('test.ManualClock', FrameClock)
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

local function mount(root_widget, width, height)
    local clock = ManualClock()
    local scheduler = Scheduler(clock)
    local owner = RenderOwner()
    owner:set_viewport(Constraints.tight(width or 800, height or 600))
    local binding = WidgetsBinding.ensure_initialized():attach(root_widget, owner, scheduler)
    local canvas = RecordCanvas()
    local function pump(dt)
        if dt and dt > 0 then
            clock:tick(dt)
        end
        binding:flush_build()
        owner:layout()
        owner:paint(canvas)
    end
    local function advance(seconds, step)
        local slice = step or 0.02
        local remaining = seconds
        while remaining > 0 do
            local dt = remaining < slice and remaining or slice
            pump(dt)
            remaining = remaining - dt
        end
    end
    pump(0)
    return {
        clock = clock,
        scheduler = scheduler,
        owner = owner,
        binding = binding,
        canvas = canvas,
        pump = pump,
        advance = advance
    }
end

local function find_element(root, predicate)
    if not root then
        return nil
    end
    if predicate(root) then
        return root
    end
    for _, child in ipairs(root:element_children()) do
        local found = find_element(child, predicate)
        if found then
            return found
        end
    end
    return nil
end

local function find_by_key(root, key)
    return find_element(root, function (el)
        return el.widget and el.widget.key == key
    end)
end

local function rect_for_key(env, key)
    local el = find_by_key(env.binding.root_element, key)
    if not el then
        return nil
    end
    local ro = el:first_render_object()
    if not ro then
        return nil
    end
    local t = ro:paint_transform_to(env.owner.root)
    return Rect.from_ltwh(t.tx, t.ty, ro.size.width * t.a, ro.size.height * t.d)
end

local function center_of(rect)
    return Offset((rect.left + rect.right) * 0.5, (rect.top + rect.bottom) * 0.5)
end

F.section('CE-1: collector identity and anchored layout')

F.test('collector exports preserve direct-source identity', function ()
    F.eq(render.RenderAnchoredPosition, RenderAnchoredPosition, 'render.RenderAnchoredPosition identity')
    F.eq(widgets.AnchoredPosition, AnchoredPosition, 'widgets.AnchoredPosition identity')
    F.eq(widgets.Popover, Popover, 'widgets.Popover identity')
    F.eq(widgets.PopoverController, PopoverController, 'widgets.PopoverController identity')
    F.eq(player.PlayerExtensionPopup, PlayerExtensionPopup, 'player.PlayerExtensionPopup identity')
    F.eq(
        player.PlayerExtensionPopupRow, ext_controls_mod.PlayerExtensionPopupRow,
        'player.PlayerExtensionPopupRow identity'
    )
    F.eq(player.AutoHideScope, AutoHideScope, 'player.AutoHideScope identity')
end)

F.test('RenderAnchoredPosition flips on overflow, clamps edges, and keeps outside hit-test transparent', function ()
    local resolved = nil
    local child = render.RenderSizedBox(120, 60)
    local box = RenderAnchoredPosition(child, {
        anchor_rect = Rect.from_ltwh(740, 560, 40, 24),
        direction = 'bottom',
        alignment = 'center',
        gap = 6,
        margin = 8,
        flip = true,
        clamp = true,
        on_resolved_direction = function (dir)
            resolved = dir
        end
    })
    box:layout(Constraints.tight(800, 600), true)
    F.eq(resolved, 'top', 'bottom overflows so popover flips to top')
    local offset = child.parent_data.offset
    F.close(offset.y, 560 - 6 - 60, 'placed above anchor with gap')
    F.close(offset.x, 800 - 8 - 120, 'clamped inside right viewport margin')
    F.eq(box:hit_test(Offset(10, 10)), nil, 'empty space outside child is hit-test transparent')
    F.eq(box:hit_test(Offset(offset.x + 10, offset.y + 10)), child, 'point inside child hits child')
end)

F.section('CE-1: Popover triggers, hover bridge, groups, ESC and lifecycle')

F.test('click popover opens, dismisses only on press+release outside, and handles ESC', function ()
    local events = {}
    local ctrl = PopoverController()
    local app = WidgetsApp({
        display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
        child = Overlay({
            initial_entries = {
                OverlayEntry({
                    builder = function ()
                        return Stack({
                            children = {
                                Positioned({
                                    left = 300,
                                    top = 250,
                                    width = 80,
                                    height = 30,
                                    child = Popover({
                                        key = 'click-pop',
                                        controller = ctrl,
                                        trigger = 'click',
                                        animation_duration = 0,
                                        on_open_changed = function (open)
                                            events[#events + 1] = open
                                        end,
                                        child = Container({ key = 'click-anchor', width = 80, height = 30 }),
                                        content = Container({ key = 'click-content', width = 140, height = 60 })
                                    })
                                })
                            }
                        })
                    end
                })
            }
        })
    })
    local env = mount(app, 800, 600)
    local anchor_rect = rect_for_key(env, 'click-anchor')
    F.ok(anchor_rect ~= nil, 'anchor mounted')
    F.eq(find_by_key(env.binding.root_element, 'click-content'), nil, 'content hidden before click')

    local p = center_of(anchor_rect)
    env.owner:dispatch_pointer('down', p, 'left')
    env.owner:dispatch_pointer('up', p, 'left')
    env.pump(0)
    F.eq(ctrl:is_open(), true, 'click opens popover')
    F.ok(find_by_key(env.binding.root_element, 'click-content') ~= nil, 'content mounted in overlay')
    F.eq(#events, 1, 'on_open_changed fired once on open')

    -- Press inside content, drag outside and release: must NOT dismiss
    local content_rect = rect_for_key(env, 'click-content')
    env.owner:dispatch_pointer('down', center_of(content_rect), 'left')
    env.owner:dispatch_pointer('up', Offset(20, 20), 'left')
    env.pump(0)
    F.eq(ctrl:is_open(), true, 'drag from content to outside does not dismiss')

    -- Press and release outside: dismisses
    env.owner:dispatch_pointer('down', Offset(20, 20), 'left')
    env.owner:dispatch_pointer('up', Offset(20, 20), 'left')
    env.pump(0)
    F.eq(ctrl:is_open(), false, 'press and release outside dismisses popover')
    F.eq(find_by_key(env.binding.root_element, 'click-content'), nil, 'content unmounted after close')

    -- Reopen and close via ESC
    ctrl:open()
    env.pump(0)
    local pop_el = find_by_key(env.binding.root_element, 'click-pop')
    F.eq(pop_el.state:can_handle_key(KeyEvent({ key = 'ESC', type = 'press' })), true, 'open popover claims ESC')
    F.eq(pop_el.state:handle_key(KeyEvent({ key = 'ESC', type = 'press' })), true, 'ESC closes popover')
    env.pump(0)
    F.eq(ctrl:is_open(), false, 'popover closed by ESC')
    env.binding:dispose()
end)

F.test('hover popover honors open_delay, hover bridge, close_delay, and zero-idle ticker', function ()
    local ctrl = PopoverController()
    local app = WidgetsApp({
        display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
        child = Overlay({
            initial_entries = {
                OverlayEntry({
                    builder = function ()
                        return Stack({
                            children = {
                                Positioned({
                                    left = 300,
                                    top = 400,
                                    width = 40,
                                    height = 30,
                                    child = Popover({
                                        controller = ctrl,
                                        trigger = 'hover',
                                        preferred_direction = 'top',
                                        open_delay = 0.15,
                                        close_delay = 0.2,
                                        animation_duration = 0.1,
                                        child = Container({ key = 'hover-anchor', width = 40, height = 30 }),
                                        content = Container({ key = 'hover-content', width = 100, height = 40 })
                                    })
                                })
                            }
                        })
                    end
                })
            }
        })
    })
    local env = mount(app, 800, 600)
    local anchor_rect = rect_for_key(env, 'hover-anchor')

    -- Brief hover then leave before open_delay cancels open
    env.owner:dispatch_pointer('move', center_of(anchor_rect))
    env.advance(0.08)
    F.eq(ctrl:is_open(), false, 'not open before open_delay')
    env.owner:dispatch_pointer('move', Offset(10, 10))
    env.advance(0.2)
    F.eq(ctrl:is_open(), false, 'leaving early cancels open')
    F.eq(env.scheduler:is_frame_scheduled(), false, 'zero-idle after cancelled hover')

    -- Stay hovered past open_delay -> opens and finishes animation
    env.owner:dispatch_pointer('move', center_of(anchor_rect))
    env.advance(0.20)
    F.eq(ctrl:is_open(), true, 'opens after open_delay')
    env.advance(0.16)
    F.eq(env.scheduler:is_frame_scheduled(), false, 'zero-idle once open animation settles')

    -- Move across gap into popup content before close_delay -> stays open (hover bridge)
    local content_rect = rect_for_key(env, 'hover-content')
    F.ok(content_rect ~= nil, 'hover popup content present')
    env.owner:dispatch_pointer('move', Offset(anchor_rect.left + 20, anchor_rect.top - 2))
    env.advance(0.06)
    env.owner:dispatch_pointer('move', center_of(content_rect))
    env.advance(0.30)
    F.eq(ctrl:is_open(), true, 'hovering into popup cancels close timer')

    -- Leave both -> closes after close_delay + exit animation -> zero-idle
    env.owner:dispatch_pointer('move', Offset(10, 10))
    env.advance(0.10)
    F.eq(ctrl:is_open(), true, 'still open within close_delay grace')
    env.advance(0.16)
    F.eq(ctrl:is_open(), false, 'closes after close_delay')
    env.advance(0.16)
    F.eq(find_by_key(env.binding.root_element, 'hover-content'), nil, 'overlay entry detached after exit animation')
    F.eq(env.scheduler:is_frame_scheduled(), false, 'zero-idle after close animation completes')
    env.binding:dispose()
end)

F.test('mutual exclusion group closes previous popover and scale inheritance matches LayoutScaleBox', function ()
    local ctrl_a = PopoverController()
    local ctrl_b = PopoverController()
    local app = WidgetsApp({
        display = DisplaySnapshot({ width = 900, height = 600, initialized = true }),
        child = Overlay({
            initial_entries = {
                OverlayEntry({
                    builder = function ()
                        return LayoutScaleBox(Stack({
                                children = {
                                    Positioned({
                                        left = 100,
                                        top = 200,
                                        width = 40,
                                        height = 20,
                                        child = Popover({
                                            controller = ctrl_a,
                                            trigger = 'manual',
                                            group = 'demo-group',
                                            animation_duration = 0,
                                            child = Container({ key = 'grp-a', width = 40, height = 20 }),
                                            content = Container({ key = 'grp-a-content', width = 80, height = 30 })
                                        })
                                    }),
                                    Positioned({
                                        left = 220,
                                        top = 200,
                                        width = 40,
                                        height = 20,
                                        child = Popover({
                                            controller = ctrl_b,
                                            trigger = 'manual',
                                            group = 'demo-group',
                                            animation_duration = 0,
                                            child = Container({ key = 'grp-b', width = 40, height = 20 }),
                                            content = Container({ key = 'grp-b-content', width = 80, height = 30 })
                                        })
                                    })
                                }
                            }), { scale = Size(1.5, 1.5), alignment = Offset.zero(), clip = false })
                    end
                })
            }
        })
    })
    local env = mount(app, 900, 600)
    ctrl_a:open()
    env.pump(0)
    F.eq(ctrl_a:is_open(), true, 'group popover A opened')
    local scaled_rect = rect_for_key(env, 'grp-a-content')
    F.close(scaled_rect:width(), 80 * 1.5, 'popover content inherits 1.5x width scale')
    F.close(scaled_rect:height(), 30 * 1.5, 'popover content inherits 1.5x height scale')

    ctrl_b:open()
    env.pump(0)
    F.eq(ctrl_a:is_open(), false, 'opening B closes A in same group')
    F.eq(ctrl_b:is_open(), true, 'B stays open')
    env.binding:dispose()
end)

F.section('CE-1: AutoHide keep-visible leases, right ordering and extension_popup slot')

F.test('AutoHideController acquire_keep_visible ref-counts and blocks hiding until released', function ()
    local ctrl = AutoHideController(true)
    local env = mount(WidgetsApp({
            display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
            child = AutoHide({
                controller = ctrl,
                timeout = 0.5,
                fade_duration = 0,
                bottom_hover = true,
                hover_zone = 100,
                child = Container({ width = 800, height = 600 })
            })
        }), 800, 600)

    local release_one = ctrl:acquire_keep_visible('popup-1')
    local release_two = ctrl:acquire_keep_visible('popup-2')
    F.eq(ctrl:is_keep_visible(), true, 'keep_visible active')
    F.eq(ctrl:keep_visible_count(), 2, 'keep_visible ref-count is 2')

    -- Timeout, leave, and out-of-zone activity must not hide while held
    env.pump(1.0)
    F.eq(ctrl.visible, true, 'timeout blocked while keep_visible held')
    ctrl:leave()
    env.pump(0.1)
    F.eq(ctrl.visible, true, 'leave blocked while keep_visible held')
    ctrl:activity(400, 200, Rect.from_ltwh(0, 0, 800, 600))
    env.pump(0.1)
    F.eq(ctrl.visible, true, 'out-of-zone activity blocked while keep_visible held')

    -- Releasing once (plus duplicate call) leaves count at 1 -> still held
    F.eq(release_one(), true, 'first release succeeds')
    F.eq(release_one(), false, 'duplicate release is idempotent')
    F.eq(ctrl:keep_visible_count(), 1, 'count decremented once')
    env.pump(1.0)
    F.eq(ctrl.visible, true, 'still kept visible with second lease active')

    -- Releasing second lease resumes normal timeout
    F.eq(release_two(), true, 'second release succeeds')
    F.eq(ctrl:is_keep_visible(), false, 'keep_visible cleared')
    env.pump(0.6)
    F.eq(ctrl.visible, false, 'auto-hide resumes after all leases released')
    env.binding:dispose()
end)

F.test('right control geometry places settings next to ontop and right_controls beside settings', function ()
    local geo = player_geo_mod.geometry_for('original', 1000, 600, {
        ontop_button = true,
        settings_button = true,
        info_button = true,
        right_control_count = 1
    })
    F.ok(geo.right.fullscreen.left > geo.right.ontop.left, 'fullscreen is rightmost, then ontop')
    F.ok(geo.right.ontop.left > geo.right.settings.left, 'settings sits immediately left of ontop')
    F.close(geo.right.ontop.left - geo.right.settings.left, 45, 'settings step from ontop is 45')
    F.ok(geo.right.settings.left > geo.right.right_controls.left, 'right_controls sits immediately left of settings')
    F.ok(geo.right.right_controls.left > geo.right.info.left, 'info sits left of right_controls')
end)

F.test('player.controls.extension_popup slot assembles beside settings and holds AutoHide lease when open', function ()
    local session = define_session_mod.DefineSession()
    session.modules:add('player', player)
    session:define_start()
    session:define(
        'ext-popup-test',
        [[
        local p = require('player')
        bind('player.controls.extension_popup', p.PlayerControlButton({
            key = 'ext-popup-item',
            icon = 'star',
            tooltip = 'Star Action',
            on_click = function () end
        }))
    ]]
    )
    session:define_end()
    local root_desc = define_slot_mod
        .CompositionAssembler(session:contribution_snapshot())
        :assemble(composition_mod.build_app_description())
    local actions = HostActions({ open_settings = function () end })
    local store = PlayerStore({ duration = 100, idle_active = false })
    local env = mount(WidgetsApp({
            display = DisplaySnapshot({ width = 1280, height = 720, initialized = true }),
            child = HostActionsScope({
                actions = actions,
                child = PlayerScope({
                    store = store,
                    child = root_desc
                })
            })
        }), 1280, 720)

    local trigger_rect = rect_for_key(env, 'player-extension-popup-trigger')
    F.ok(trigger_rect ~= nil, 'extension popup trigger button rendered')
    -- With settings enabled (scale 1.5): fullscreen=37, ontop=82, settings=127, trigger=172
    F.close((trigger_rect.left + trigger_rect.right) * 0.5, 1280 - 172 * 1.5, 'trigger sits beside settings')

    -- Click trigger to open extension popup -> AutoHide keep-visible acquired & item mounted
    local p = center_of(trigger_rect)
    env.owner:dispatch_pointer('down', p, 'left')
    env.owner:dispatch_pointer('up', p, 'left')
    env.pump(0.2)
    F.ok(find_by_key(env.binding.root_element, 'ext-popup-item') ~= nil, 'extension popup item mounted when opened')

    local auto_hide_el = find_element(env.binding.root_element, function (el)
        return el.widget and el.widget.__class == AutoHide
    end)
    F.ok(auto_hide_el ~= nil and auto_hide_el.widget.controller:is_keep_visible(), 'open popup holds AutoHide lease')

    -- Close trigger -> lease released
    env.owner:dispatch_pointer('down', p, 'left')
    env.owner:dispatch_pointer('up', p, 'left')
    env.pump(0.2)
    F.eq(auto_hide_el.widget.controller:is_keep_visible(), false, 'closing popup releases AutoHide lease')
    env.binding:dispose()
end)

F.test('disposing an open animated Popover during finalize does not throw build-locked error', function ()
    local ctrl = PopoverController()
    local closed_notified = false
    local show_anchor = true
    ---@type test.PopoverDisposeHostState?
    local root_state
    ---@class test.PopoverDisposeHost: StatefulWidget
    ---@overload fun(): self
    local Host = std.class.new('test.PopoverDisposeHost', widgets.StatefulWidget)
    ---@class test.PopoverDisposeHostState: State
    ---@overload fun(): self
    local HostState = std.class.new('test.PopoverDisposeHostState', widgets.State)
    function HostState:init_state()
        root_state = self
    end
    function HostState:build()
        if not show_anchor then
            return Container({ width = 10, height = 10 })
        end
        return Popover({
            controller = ctrl,
            trigger = 'manual',
            animation_duration = 0.2,
            on_open_changed = function (open)
                if not open then
                    closed_notified = true
                end
            end,
            child = Container({ width = 40, height = 24 }),
            content = Container({ width = 80, height = 40 })
        })
    end
    function Host:create_state()
        return HostState()
    end
    local env = mount(WidgetsApp({
            display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
            child = Overlay({
                initial_entries = {
                    OverlayEntry({
                        builder = function ()
                            return Host()
                        end
                    })
                }
            })
        }), 800, 600)
    ctrl:open()
    env.advance(0.06)
    show_anchor = false
    root_state:set_state()
    env.pump(0.02)
    env.pump(0.02)
    F.eq(closed_notified, true, 'dispose notifies on_open_changed(false)')
    F.eq(env.scheduler:is_frame_scheduled(), false, 'zero-idle after unmounting mid-animation popover')
    env.binding:dispose()
end)

F.test('PlayerExtensionPopup mounts cleanly inside ConfigScope with ConfigWatch active', function ()
    local store = ConfigStore()
    player_config_schema.register_defaults(store.registry)
    local auto_hide_ctrl = AutoHideController()
    local env = mount(WidgetsApp({
            display = DisplaySnapshot({ width = 800, height = 600, initialized = true }),
            child = ConfigScope({
                store = store,
                child = AutoHideScope({
                    controller = auto_hide_ctrl,
                    child = Overlay({
                        initial_entries = {
                            OverlayEntry({
                                builder = function ()
                                    return Stack({
                                        children = {
                                            Positioned({
                                                right = 80,
                                                bottom = 40,
                                                child = PlayerExtensionPopup({
                                                    children = {
                                                        Container({ key = 'cfg-popup-item', width = 32, height = 32 })
                                                    }
                                                })
                                            })
                                        }
                                    })
                                end
                            })
                        }
                    })
                })
            })
        }), 800, 600)
    local trigger = find_by_key(env.binding.root_element, 'player-extension-popup-trigger')
    F.ok(trigger ~= nil, 'PlayerExtensionPopup trigger mounts inside ConfigScope without provider lookup error')
    store:set('player.controls.extension_popup_open_delay', 0.05)
    env.pump(0.01)
    F.ok(
        find_by_key(env.binding.root_element, 'player-extension-popup-trigger') ~= nil,
        'ConfigWatch rebuilds PlayerExtensionPopup cleanly after config update'
    )
    env.binding:dispose()
end)

F.test('Popover click trigger works with clickable Button child and avoids double toggle', function ()
    local material = require 'material'
    local Button = material.Button
    local Theme = material.Theme
    local ThemeData = material.ThemeData

    local ctrl_auto = PopoverController(false)
    local auto_clicks = 0
    local ctrl_manual_toggle = PopoverController(false)
    local manual_clicks = 0

    local env = mount(Theme({
            data = ThemeData(),
            child = Overlay({
                initial_entries = {
                    OverlayEntry({
                        builder = function ()
                            return Stack({
                                children = {
                                    Positioned({
                                        left = 40,
                                        top = 40,
                                        child = Popover({
                                            controller = ctrl_auto,
                                            trigger = 'click',
                                            animation_duration = 0,
                                            content = Container({ key = 'btn-pop-auto', width = 80, height = 30 }),
                                            child = Button({
                                                key = 'auto-trigger-btn',
                                                label = 'Open',
                                                on_click = function ()
                                                    auto_clicks = auto_clicks + 1
                                                end
                                            })
                                        })
                                    }),
                                    Positioned({
                                        left = 200,
                                        top = 40,
                                        child = Popover({
                                            controller = ctrl_manual_toggle,
                                            trigger = 'hover_and_click',
                                            animation_duration = 0,
                                            content = Container({ key = 'btn-pop-manual', width = 80, height = 30 }),
                                            child = Button({
                                                key = 'manual-trigger-btn',
                                                label = 'Toggle',
                                                on_click = function ()
                                                    manual_clicks = manual_clicks + 1
                                                    ctrl_manual_toggle:toggle()
                                                end
                                            })
                                        })
                                    })
                                }
                            })
                        end
                    })
                }
            })
        }), 600, 400)

    -- Press on Button then release outside -> must NOT open popover
    env.owner:dispatch_pointer('down', Offset(60, 55), 'left')
    env.owner:dispatch_pointer('up', Offset(500, 350), 'left')
    env.pump(0)
    F.eq(ctrl_auto:is_open(), false, 'dragging off clickable Button does not open click Popover')

    -- Click inside Button child -> both Button.on_click and Popover open fire
    env.owner:dispatch_pointer('down', Offset(60, 55), 'left')
    env.owner:dispatch_pointer('up', Offset(60, 55), 'left')
    env.pump(0)
    F.eq(auto_clicks, 1, 'clickable Button child still receives on_click')
    F.eq(ctrl_auto:is_open(), true, 'Popover click trigger opens when child Button consumes click')

    -- Dismiss via barrier outside click
    env.owner:dispatch_pointer('down', Offset(500, 350), 'left')
    env.owner:dispatch_pointer('up', Offset(500, 350), 'left')
    env.pump(0)
    F.eq(ctrl_auto:is_open(), false, 'barrier click closes Button-triggered Popover')

    -- Click Button that already toggles controller in on_click -> opens once (no double toggle)
    env.owner:dispatch_pointer('down', Offset(220, 55), 'left')
    env.owner:dispatch_pointer('up', Offset(220, 55), 'left')
    env.pump(0)
    F.eq(manual_clicks, 1, 'manual-toggle Button on_click fires once')
    F.eq(ctrl_manual_toggle:is_open(), true, 'Popover does not double-toggle when child on_click toggled controller')
    env.binding:dispose()
end)

F.test('RenderOwner:dispose clears pointer down and up listener tables', function ()
    local owner = RenderOwner()
    owner:set_viewport(Constraints.tight(200, 200))
    local root = require('src.render.sized_box').RenderSizedBox(200, 200)
    owner:set_root(root)
    owner:layout()

    local down_calls = 0
    local up_calls = 0
    owner:add_pointer_down_listener(function () down_calls = down_calls + 1 end)
    owner:add_pointer_up_listener(function () up_calls = up_calls + 1 end)

    owner:dispatch_pointer('down', Offset(10, 10), 'left')
    owner:dispatch_pointer('up', Offset(10, 10), 'left')
    F.eq(down_calls, 1, 'pointer down listener fires before dispose')
    F.eq(up_calls, 1, 'pointer up listener fires before dispose')

    owner:dispose()
    owner:dispatch_pointer('down', Offset(10, 10), 'left')
    owner:dispatch_pointer('up', Offset(10, 10), 'left')
    F.eq(down_calls, 1, 'pointer down listener cleared on dispose')
    F.eq(up_calls, 1, 'pointer up listener cleared on dispose')
end)

F.test('Popover blocks click-through and shields underlying tooltip/thumbfast hover', function ()
    local tooltip_mod = require 'player.src.tooltip'
    local PlayerTooltip = tooltip_mod.PlayerTooltip
    local GestureDetector = widgets.GestureDetector

    local ctrl = PopoverController(true)
    local underlying_clicks = 0
    local underlying_hovers = 0

    local env = mount(Overlay({
            initial_entries = {
                OverlayEntry({
                    builder = function ()
                        return Stack({
                            children = {
                                Positioned({
                                    left = 100,
                                    top = 100,
                                    width = 240,
                                    height = 120,
                                    child = PlayerTooltip({
                                        text = 'seekbar',
                                        on_hover_point = function ()
                                            underlying_hovers = underlying_hovers + 1
                                        end,
                                        child = GestureDetector(Container({ width = 240, height = 120 }), {
                                            on_click = function ()
                                                underlying_clicks = underlying_clicks + 1
                                            end
                                        })
                                    })
                                }),
                                Positioned({
                                    left = 180,
                                    top = 240,
                                    child = Popover({
                                        controller = ctrl,
                                        trigger = 'hover_and_click',
                                        preferred_direction = 'top',
                                        gap = 8,
                                        animation_duration = 0,
                                        barrier_dismissible = false,
                                        content = Container({
                                            key = 'blocking-popup-surface',
                                            width = 160,
                                            height = 100
                                        }),
                                        child = Container({ width = 40, height = 24 })
                                    })
                                })
                            }
                        })
                    end
                })
            }
        }), 600, 400)

    local surface = find_by_key(env.binding.root_element, 'blocking-popup-surface')
    F.ok(surface ~= nil, 'hover_and_click popover surface mounted')
    local surface_ro = surface:first_render_object()
    local tx = surface_ro:paint_transform_to(env.owner.root)
    local inside = Offset(tx.tx + surface_ro.size.width * 0.5, tx.ty + surface_ro.size.height * 0.5)

    env.owner:dispatch_pointer('move', inside)
    env.owner:dispatch_pointer('down', inside, 'left')
    env.owner:dispatch_pointer('up', inside, 'left')
    env.pump(0)
    F.eq(underlying_clicks, 0, 'clicking popup surface does not pass through to underlying layer')
    F.eq(underlying_hovers, 0, 'hovering inside popup surface does not trigger underlying tooltip/thumbfast')
    env.binding:dispose()
end)

F.test('PlayerExtensionPopup shrinks to natural row width instead of max_width and themes rows', function ()
    local theme_mod = require 'player.src.theme'
    local Row = widgets.Row
    local Text = widgets.Text

    local custom_theme = theme_mod.PlayerThemeData({
        side_button_size = 28,
        time_font_size = 20
    })
    local env = mount(theme_mod.PlayerTheme({
            data = custom_theme,
            child = Overlay({
                initial_entries = {
                    OverlayEntry({
                        builder = function ()
                            return Stack({
                                children = {
                                    Positioned({
                                        left = 200,
                                        top = 260,
                                        child = PlayerExtensionPopup({
                                            key = 'themed-ext-popup',
                                            trigger = 'click',
                                            animation_duration = 0,
                                            children = {
                                                ext_controls_mod.PlayerExtensionPopupRow({
                                                    key = 'themed-popup-row',
                                                    icon = 'science',
                                                    label = 'Demo',
                                                    trailing = Container({ width = 24, height = 24 })
                                                }),
                                                Row({
                                                    key = 'plain-max-row',
                                                    children = {
                                                        Text('Toggle'),
                                                        Container({ width = 20, height = 20 })
                                                    }
                                                })
                                            }
                                        })
                                    })
                                }
                            })
                        end
                    })
                }
            })
        }), 800, 500)

    local pop_el = find_by_key(env.binding.root_element, 'themed-ext-popup')
    pop_el.state._controller:open()
    env.pump(0)

    local row_el = find_by_key(env.binding.root_element, 'themed-popup-row')
    local plain_el = find_by_key(env.binding.root_element, 'plain-max-row')
    F.ok(row_el ~= nil and plain_el ~= nil, 'popup rows mounted')
    local row_w = row_el:first_render_object().size.width
    local plain_w = plain_el:first_render_object().size.width
    F.ok(row_w < 260, 'popup row does not stretch to full 320px max_width')
    F.close(row_w, plain_w, 'multiple rows align to natural max row width', 0.5)
    F.ok(row_el:first_render_object().size.height >= 24, 'popup row height follows PlayerTheme role cell_size')
    env.binding:dispose()
end)
