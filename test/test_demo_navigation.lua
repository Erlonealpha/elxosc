-- Exercise the demo through its mounted buttons, pointer routing and host ESC.
---@diagnostic disable: undefined-field, need-check-nil

local F = require 'framework'
local mp_stub = require 'mp_stub'
mp_stub.install()

local app_mod = require 'host.mpv_player_app'
local main_layout = require 'player.src.composition'
local demo_mod = require 'demo'
local define_mod = require 'host.mpv_define'
local geometry = require 'src.foundation.geometry'

local App = app_mod.PlayerHostApp
local Demo = demo_mod.Demo
local Offset = geometry.Offset
local fake = mp_stub.fake

local function find_element(element, predicate)
    if predicate(element) then
        return element
    end
    for _, child in ipairs(element:element_children()) do
        local found = find_element(child, predicate)
        if found then
            return found
        end
    end
end

local function mount_demo()
    mp_stub.reset()
    local define = define_mod.MpDefine()
    define.session.modules:add('development-demo', { create_demo = demo_mod.create_content })
    define.session:define_start()
    define.session:define('elxosc-demo', demo_mod.define_source)
    define:close()
    local root = assert((define:assemble(main_layout.build_app_description())))
    local app = App(root, {
        player_store = require('player.src.context').PlayerStore({ duration = 100, idle_active = false })
    })
    app:render()
    assert(fake.log['elxosc-demo'] == nil, 'Demo is constructed only after opening')
    fake.log['elxosc-demo-open']()
    app:render()
    local element = find_element(app.binding.root_element, function (candidate)
        return candidate.widget.__class == Demo
    end)
    assert(element, 'demo home must be mounted')
    return app, element.state
end

local function interactive_rect(app, key)
    local element = find_element(app.binding.root_element, function (candidate)
        return candidate.widget.key == key
    end)
    assert(element, 'missing demo control: ' .. key)
    local node = element:first_render_object()
    -- A card's decoration is below its GestureDetector; a Button starts at it.
    while node do
        for _, region in ipairs(app.owner:pointer_regions()) do
            if region.node == node then
                return region.rect
            end
        end
        node = node.parent
    end
    error('demo control has no visible input region: ' .. key)
end

local function click_at(app, point)
    app.owner:dispatch_pointer('down', point, 'left')
    app.owner:dispatch_pointer('up', point, 'left')
    app:render()
end

local function click(app, key)
    local rect = interactive_rect(app, key)
    click_at(app, Offset((rect.left + rect.right) / 2, (rect.top + rect.bottom) / 2))
end

local function escape(app)
    assert(fake.bindings_enabled_sections['elxosc-navigation'], 'ESC must be claimed')
    fake.binding_sections['elxosc-navigation'].list[1][2]()
    app:render()
end

F.section('demo: N3 navigation')

F.test('Define launcher closes, disposes and reopens Demo within one runtime', function ()
    local app, home = mount_demo()
    local owner, presenter = app.owner, app.presenter
    fake.log['elxosc-demo']()
    app:render()
    click(app, 'demo-close')
    F.ok(not home:is_mounted(), 'close disposes the Demo State')
    F.eq(fake.log['elxosc-demo'], nil, 'closed Demo removes its message handler')
    F.eq(fake.props['user-data/elxosc-demo-open'], 'false', 'close publishes launcher state')
    F.eq(fake.bindings_enabled_sections['elxosc-navigation'], nil, 'closed Demo leaves ESC unclaimed')
    local trigger = interactive_rect(app, 'player-extension-popup-trigger')
    F.close((trigger.left + trigger.right) / 2, 1280 - 127 * 1.5, 'extension popup trigger sits next to pin button')
    F.close((trigger.top + trigger.bottom) / 2, 720 - 40 * 1.5, 'extension popup trigger shares bottom control row')
    click(app, 'player-extension-popup-trigger')
    click(app, 'demo-launch-button')
    local reopened = find_element(app.binding.root_element, function (candidate)
        return candidate.widget.__class == Demo
    end)
    F.ok(reopened ~= nil and reopened.state ~= home, 'reopen constructs a fresh Demo State')
    F.eq(reopened.state.count, 0, 'reopen starts a fresh counter')
    fake.log['elxosc-demo-open']()
    app:render()
    F.eq(reopened.state.count, 0, 'opening an already open Demo preserves State')
    F.eq(app.owner, owner, 'same render owner after close and reopen')
    F.eq(app.presenter, presenter, 'same presenter after close and reopen')
    app:shutdown()
    F.eq(fake.log['elxosc-demo-open'], nil, 'launcher handler is removed on shutdown')
end)

F.test('Page button returns a result and preserves the home State and renderer', function ()
    local app, home = mount_demo()
    local owner, presenter, overlay = app.owner, app.presenter, fake.overlay
    local navigator = home.widget.navigator
    F.contains(overlay.data, 'Navigation', 'navigation controls are rendered')
    F.eq(#navigator.routes, 1, 'demo uses the initial WindowLayer Page')
    F.eq(fake.bindings_enabled_sections['elxosc-navigation'], nil, 'home leaves ESC to the host')
    fake.log['elxosc-demo']()
    app:render()
    click(app, 'demo-open-page')
    F.contains(overlay.data, 'Page + Route', 'details page is visible')
    F.ok(not overlay.data:find('Anchor', 1, true), 'opaque Page hides the home demo')
    F.ok(home:is_mounted(), 'home State is maintained while covered')
    click(app, 'demo-page-back')
    F.eq(home.navigation_result, 'Page: done', 'returned value reaches the demo')
    F.eq(home.navigation_returns, 1, 'result is delivered once')
    F.eq(home.count, 1, 'home counter is retained')
    F.contains(overlay.data, 'Result: Page: done', 'returned result is painted')
    F.contains(overlay.data, 'Anchor', 'home content is visible again')
    F.eq(app.owner, owner, 'same render owner')
    F.eq(app.presenter, presenter, 'same presenter')
    ---@diagnostic disable-next-line: preferred-local-alias
    F.eq(fake.overlay, overlay, 'same host overlay')
    F.eq(fake.bindings_enabled_sections['elxosc-navigation'], nil, 'return releases ESC')
    app:shutdown()
end)

F.test('Popup buttons, card and barrier have distinct outcomes', function ()
    local app, home = mount_demo()
    click(app, 'demo-open-popup')
    F.contains(fake.overlay.data, 'PopupRoute', 'popup is rendered')
    F.contains(fake.overlay.data, 'Anchor', 'home remains visible below popup')
    local card = interactive_rect(app, 'demo-navigation-card')
    click_at(app, Offset(card.left + 5, card.top + 5))
    F.eq(#home.widget.navigator.routes, 2, 'clicking card padding does not dismiss')
    click(app, 'demo-popup-confirm')
    F.contains(fake.overlay.data, 'Result: Popup: confirmed', 'confirmation result is shown')
    click(app, 'demo-open-popup')
    click(app, 'demo-popup-cancel')
    F.contains(fake.overlay.data, 'Result: Popup: cancelled', 'cancel result is shown')
    click(app, 'demo-open-popup')
    click_at(app, Offset(2, 2))
    F.contains(fake.overlay.data, 'Result: Popup: dismissed', 'barrier dismissal is shown')
    F.eq(home.navigation_returns, 3, 'each popup completes exactly once')
    F.eq(home.count, 0, 'barrier does not activate the underlying demo controls')
    app:shutdown()
end)

F.test('ESC and demo commands share the live Navigator and clean up on shutdown', function ()
    local app, home = mount_demo()
    fake.log['elxosc-demo']('page')
    fake.log['elxosc-demo']('page')
    app:render()
    F.eq(#home.widget.navigator.routes, 2, 'repeated command does not duplicate a route')
    escape(app)
    F.contains(fake.overlay.data, 'Result: Page: dismissed', 'ESC returns to home without a value')
    fake.log['elxosc-demo']('popup')
    app:render()
    escape(app)
    F.contains(fake.overlay.data, 'Result: Popup: dismissed', 'ESC dismisses the popup')
    F.eq(home.navigation_returns, 2, 'one result per ESC')
    F.eq(fake.bindings_enabled_sections['elxosc-navigation'], nil, 'home releases ESC again')
    fake.log['elxosc-demo']('unknown')
    F.eq(home.count, 0, 'unknown commands do not mutate the demo')
    fake.log['elxosc-demo']('popup')
    app:render()
    app:shutdown()
    F.eq(fake.log['elxosc-demo'], nil, 'demo message is unregistered')
    F.eq(home.result_unsubscribe, nil, 'pending result subscription is released')
    F.eq(fake.bindings_enabled_sections['elxosc-navigation'], nil, 'shutdown releases ESC')
end)

F.test('closing Demo while its motion animation is running does not fail on dispose lock', function ()
    local app, home = mount_demo()
    home:_animate('animation')
    F.ok(home.motion_controller:is_animating(), 'demo motion animation starts running')
    click(app, 'demo-close')
    F.ok(not home:is_mounted(), 'demo unmounts cleanly when closed mid-animation')
    F.ok(not home.motion_controller:is_animating(), 'motion controller is stopped after close')
    F.eq(home.motion_controller.status, 'stopped', 'motion controller status is stopped after close')
    app:shutdown()
end)
