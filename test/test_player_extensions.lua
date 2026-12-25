-- Append-only player control slots: assembly, scaled input and public buttons.
---@namespace test.playerextensions
---@using elxosc
---@diagnostic disable: undefined-field, inject-field, need-check-nil, unused

local F = require 'framework'
local std = require 'elxlibs.std'
local text_layout = require 'src.text.text_layout'
local geometry = require 'src.foundation.geometry'
local Constraints = require('src.layout.constraints').Constraints
local RenderOwner = require('src.render.render_owner').RenderOwner
local WidgetBinding = require('src.widgets.binding').WidgetBinding
local WidgetsApp = require('player.src.ambients').PlayerApp
local DisplaySnapshot = require('src.widgets.ambient').DisplaySnapshot
local PlayerScope = require('player.src.context').PlayerScope
local PlayerStore = require('player.src.context').PlayerStore
local ContributionRegistry = require('define.src.slot').ContributionRegistry
local CompositionAssembler = require('define.src.slot').CompositionAssembler
local extension_mod = require 'player.src.extension_controls'
local geometry_for = require('player.src.geometry').geometry_for
local main_layout = require 'player.src.composition'
local PlayerControlBar = extension_mod.PlayerControlBar
local PlayerControlButton = extension_mod.PlayerControlButton

---@class ExtensionTextLayout: TextLayout
---@overload fun(): self
local ExtensionTextLayout = std.class.new('ExtensionTextLayout', text_layout.TextLayout)
function ExtensionTextLayout:line_width(line, style)
    return #line * style.font_size * 0.5
end
text_layout.set_default(ExtensionTextLayout())

F.section('player extensions')

F.test('aggregates expose the same public control classes and options stay immutable', function ()
    F.eq(require('player').PlayerControlBar, PlayerControlBar, 'player bar identity')
    F.eq(require('player').PlayerControlButton, PlayerControlButton, 'DSL button identity')
    local children = { PlayerControlButton({ icon = 'toggle_on' }) }
    local bar = PlayerControlBar({ children = children })
    children[2] = PlayerControlButton({ icon = 'toggle_off' })
    F.eq(bar:control_count(), 1, 'constructor copies caller children')
    F.raises(function ()
        ---@diagnostic disable-next-line: param-type-mismatch
        PlayerControlBar({ children = { false } })
    end, 'must contain Widgets', 'non-widget controls are rejected')
end)

F.test('both slots append across scopes in registration order and reject replacement', function ()
    local registry = ContributionRegistry()
    for _, side in ipairs({ 'left', 'right' }) do
        registry:add(
            'player.controls.' .. side, PlayerControlButton({ key = side .. '-a', icon = 'toggle_on' }),
            { op = 'append' }, 'first'
        )
        registry:add(
            'player.controls.' .. side, PlayerControlButton({ key = side .. '-b', icon = 'toggle_off' }),
            { op = 'append' }, 'second'
        )
        registry:add(
            'player.controls.' .. side, PlayerControlButton({ icon = 'science' }), { op = 'replace' }, 'rejected'
        )
    end
    registry:add(
        'player.controls.extra_right_control', PlayerControlButton({ icon = 'science' }), { op = 'set' }, 'old-slot'
    )
    local root, diagnostics = CompositionAssembler(registry:seal()):assemble(main_layout.build_app_description())
    F.eq(#diagnostics, 3, 'both replacements and the removed slot are rejected')
    F.eq(root.main.left_controls.children[1].key, 'left-a', 'first left contribution stays leftmost')
    F.eq(root.main.left_controls.children[2].key, 'left-b', 'second left contribution appends inward')
    F.eq(root.main.right_controls.children[1].key, 'right-b', 'second right contribution appends inward')
    F.eq(root.main.right_controls.children[2].key, 'right-a', 'first right contribution stays nearest pin')
    F.eq(main_layout.build_app().main.left_controls:control_count(), 0, 'empty left slot reserves no cells')
    F.eq(main_layout.build_app().main.right_controls:control_count(), 0, 'empty right slot reserves no cells')
end)

F.test('extension geometry fits around built-ins and collapses without overlap', function ()
    for _, profile in ipairs({ 'original', 'reduced' }) do
        local base = geometry_for(profile, 1280, 720, { info_button = true })
        local extra = geometry_for(profile, 1280, 720, {
            left_control_count = 2,
            right_control_count = 2,
            info_button = true
        })
        F.eq(extra.right.fullscreen, base.right.fullscreen, 'fullscreen stays at the edge')
        F.eq(extra.right.ontop, base.right.ontop, 'pin position stays fixed')
        F.eq(extra.right.right_controls:width(), 69, 'two fixed 24px cells have 45px steps')
        F.eq(extra.right.info.left, base.right.info.left - 90, 'later right controls move by two cells')
        F.eq(extra.side.left_controls.left, extra.volume.right + 21, 'left group clears the volume slider')
        F.ok(extra.visibility.left_controls and extra.visibility.right_controls, 'wide viewport shows both groups')
        local narrow = geometry_for(profile, 300, 180, { left_control_count = 4, right_control_count = 4 })
        F.ok(
            not narrow.visibility.left_controls and not narrow.visibility.right_controls,
            'narrow viewport hides groups before they intersect central buttons'
        )
        local compact_base = geometry_for(profile, 300, 180, {})
        F.eq(
            narrow.visibility.fullscreen, compact_base.visibility.fullscreen,
            'a hidden extension group preserves built-in visibility'
        )
        local empty = geometry_for(profile, 1280, 720, { left_control_count = 0, right_control_count = 0 })
        F.eq(empty.side.left_controls, nil, 'no left contribution has no geometry')
        F.eq(empty.right.right_controls, nil, 'no right contribution has no geometry')
    end
    for _, count in ipairs({ -1, 0.5, math.huge, 0 / 0 }) do
        F.raises(function ()
            geometry_for('original', 1280, 720, { left_control_count = count })
        end, 'PlayerLayout.left_control_count', 'invalid count is rejected')
    end
end)

F.test('scaled left and right buttons receive separate clicks and disabled buttons ignore clicks', function ()
    local registry = ContributionRegistry()
    local clicked = {}
    for _, side in ipairs({ 'left', 'right' }) do
        for index = 1, 2 do
            local key = side .. index
            registry:add(
                'player.controls.' .. side,
                PlayerControlButton({
                    key = key,
                    icon = 'toggle_on',
                    enabled = key ~= 'left2',
                    on_click = function ()
                        clicked[#clicked + 1] = key
                    end
                }),
                { op = 'append' }, key
            )
        end
    end
    local root = CompositionAssembler(registry:seal()):assemble(main_layout.build_app_description())
    local owner = RenderOwner()
    local binding = WidgetBinding.ensure_initialized():attach(WidgetsApp({
            display = DisplaySnapshot({ width = 1920, height = 1080, initialized = true }),
            child = PlayerScope({ store = PlayerStore({ idle_active = false }), child = root })
        }), owner)
    owner:set_viewport(Constraints.tight(1920, 1080))
    owner:layout()
    local layout = geometry_for('original', 1280, 720, { left_control_count = 2, right_control_count = 2 })
    local y = (layout.side.left_controls.top + 12) * 1.5
    for _, x in ipairs({
        layout.side.left_controls.left + 12,
        layout.side.left_controls.left + 57,
        layout.right.right_controls.left + 12,
        layout.right.right_controls.left + 57
    }) do
        local point = geometry.Offset(x * 1.5, y)
        owner:dispatch_pointer('move', point)
        owner:dispatch_pointer('down', point, 'left')
        owner:dispatch_pointer('up', point, 'left')
    end
    F.eq(table.concat(clicked, ','), 'left1,right2,right1', 'scale maps clicks into separate enabled cells')
    binding:dispose()
end)

local DefineSession = require('define.src.session').DefineSession
local slots = require 'define.src.slot'
local Column = require('widgets').Column

local function search_session(case)
    local session = DefineSession({
        builtins = {
            SlotWrap = slots.SlotWrap,
            SlotSpec = slots.SlotSpec,
            Column = Column,
            Button = PlayerControlButton,
            parent = case.outer and 'outer' or 'app.extension',
            duplicate = case.duplicate
        }
    })
    local function leaf()
        session:register(
            'leaf',
            [[bind({ slot = 'outer', name = 'first', pos = 'first',
            build = function () return Button({ icon = 'science', key = 'leaf' }) end })]]
        )
    end
    if case.leaf_first then
        leaf()
    end
    session:register(
        'search',
        [[
        tool, row = 0, 0
        local function make(ctx)
            local api = ctx:try_import('ext.subtitles.search')
            return Button({ key = ctx.slot, icon = 'science',
                on_click = api and api.execute or function () return 'local' end })
        end
        bind({ name = 'search', targets = {
            { slot = 'ext.subtitles.tools', build = function (ctx) tool = tool + 1; return make(ctx) end },
            { slot = 'player.controls.extension_popup', slot_version = 1,
              build = function (ctx) row = row + 1; return make(ctx) end }
        } })
    ]], { optional = { 'ext.subtitles.search' } }
    )
    if case.outer and not case.leaf_first then
        leaf()
    end
    if not case.absent then
        session:register(
            'subtitles',
            [[
            mod('search', { execute = function () return 'manager' end })
            builds = 0
            local spec = SlotSpec({ id = 'ext.subtitles.tools', default_op = 'append',
                builder = function (items)
                    builds = builds + 1
                    return Column({ children = items })
                end })
            local children = { SlotWrap(spec) }
            if duplicate then children[2] = SlotWrap(spec) end
            bind(parent, Column({ children = children }))
        ]], { provides = { modules = { search = case.api or 1 }, slots = { tools = case.version or 1 } } }
        )
    end
    if case.replace then
        session:register('third', [[bind('app.extension', Column({ children = {} }), { op = 'replace' })]])
    end
    session:finish_registration(function () end)
    return session, CompositionAssembler(session:contribution_snapshot(), { session = session })
end

F.test('sealed player tree selects one reachable location independently of the query API', function ()
    for _, case in ipairs({
        { tool = true, query = 'manager' },
        { replace = true, query = 'manager' },
        { absent = true, query = 'local' },
        { api = 2, tool = true, query = 'local' },
        { version = 2, query = 'manager' },
        { none = true },
        { duplicate = true, query = 'manager' }
    }) do
        local session, assembler = search_session(case)
        local root, diagnostics = assembler:assemble(
            case.none and Column({ children = {} }) or main_layout.build_app_description()
        )
        local env = session:env_for('search')
        F.eq(env.tool, case.tool and 1 or 0, 'tools factory count')
        F.eq(env.row, (case.none or case.tool) and 0 or 1, 'popup factory count')
        if not case.absent then
            local included = not case.replace and not case.none
            F.eq(
                session:env_for('subtitles').builds, included and (case.duplicate and 2 or 1) or 0,
                'selected builds only'
            )
        end
        if case.none then
            F.eq(#diagnostics, 3, 'both missing locations and unused manager')
        else
            local popup = root.main.extension_popup.children
            F.eq(#popup, env.row, 'no duplicate popup')
            local button = case.tool and root.extension.children[1].children[1] or popup[1]
            F.eq(
                button.key, case.tool and 'ext.subtitles.tools' or 'player.controls.extension_popup', 'actual location'
            )
            F.eq(button.on_click(), case.query, 'selected action')
        end
        if case.duplicate or case.version then
            F.ok(assert(diagnostics[1].path):find('ext.subtitles.tools', 1, true), 'path to rejected tools')
        end
    end
end)

F.test('all pending leaves affect ancestor stability before either factory executes', function ()
    for _, first in ipairs({ true, false }) do
        local calls = 0
        local session, assembler = search_session({ outer = true, leaf_first = first })
        local function group(id, limit)
            return slots.SlotWrap(slots.SlotSpec({
                    id = id,
                    default_op = 'append',
                    append_limit = limit,
                    forwards_children = true,
                    builder = function (items)
                        calls = calls + 1
                        return Column({
                            children = items --[[@as Widget[] ]]
                        })
                    end
                }))
        end
        local result, diagnostics = assembler:assemble(Column({
                children = {
                    group('outer', 1),
                    group('player.controls.extension_popup')
                }
            }))
        F.ok(diagnostics[1].message:find('unstable ancestor limit: outer', 1, true), 'identified ancestor')
        F.eq(calls, 2, 'each parent built once')
        F.eq(session:env_for('subtitles').builds, 0, 'discarded tools never built')
        F.eq(session:env_for('search').tool, 0, 'no speculative tool')
        F.eq(session:env_for('search').row, 1, 'one fallback')
        F.eq(result.children[1].children[1].key, 'leaf', 'competing leaf wins')
        F.eq(#result.children[2].children, 1, 'one visible action')
        F.eq(result.children[2].children[1].on_click(), 'manager', 'published API survives eviction')
    end
end)

F.test('hidden and absent entries never retarget a saved name or run a second factory', function ()
    local saved_id = 'ext.user.search'
    for _, mode in ipairs({ 'hidden', 'absent', 'restored' }) do
        local session = DefineSession({ builtins = { Button = PlayerControlButton } })
        if mode ~= 'absent' then
            session:register(
                'user',
                [[
                calls = 0
                local function make(ctx)
                    calls = calls + 1
                    return Button({ key = ctx.slot, icon = 'science' })
                end
                bind({ name = 'search', targets = { { slot = 'main', build = make }, { slot = 'backup', build = make } } })
            ]]
            )
        end
        session:register('other', [[bind('main', Button({ key = 'other', icon = 'science' }), { name = 'search' })]])
        session:finish_registration(function () end)
        local function slot(id)
            return slots.SlotWrap(slots.SlotSpec({
                    id = id,
                    groups = { 'tools', 'misc' },
                    default_op = 'append',
                    entry_builder = function (entries)
                        local children = {}
                        for index = 1, entries.count do
                            local item = entries[index]
                            if item.id ~= saved_id or mode ~= 'hidden' then
                                children[#children + 1] = item.widget
                            end
                        end
                        return Column({ children = children })
                    end
                }))
        end
        local assembler = CompositionAssembler(session:contribution_snapshot(), { session = session })
        local result = assembler:assemble(Column({ children = { slot('main'), slot('backup') } }))
        local visible = result.children[1].children
        F.eq(#visible, mode == 'restored' and 2 or 1, 'saved ID restored only when present and shown')
        F.eq(visible[#visible].key, 'other', 'same local name remains independent')
        F.eq(#result.children[2].children, 0, 'hidden item never falls back')
        if mode ~= 'absent' then
            F.eq(session:env_for('user').calls, 1, 'single factory')
        end
    end
end)
