-- Unit tests for RawScrollbar, Material Scrollbar, ScrollbarThemeData,
-- and MpInput UI-region window-dragging / cursor-autohide guard.

---@namespace elxosc
---@using elxosc

local F = require 'test.framework'
local widgets_mod = require 'widgets'
local material_mod = require 'material'
local catalog_mod = require 'package_catalog'
local geometry_mod = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local constraints_mod = require 'src.layout.constraints'
local pointer_event_mod = require 'src.foundation.pointer_event'
local render_owner_mod = require 'src.render.render_owner'
local raw_scrollbar_mod = require 'src.widgets.raw_scrollbar'
local material_scrollbar_mod = require 'src.material.scrollbar'
local mp_stub = require 'test.mp_stub'
local mpv_input_mod = require 'host.mpv_input'

local Offset = geometry_mod.Offset
local Rect = geometry_mod.Rect
local Color = color_mod.Color
local Constraints = constraints_mod.Constraints
local PointerEvent = pointer_event_mod.PointerEvent
local RenderOwner = render_owner_mod.RenderOwner
local WidgetBinding = widgets_mod.WidgetBinding
local ScrollController = widgets_mod.ScrollController
local SingleChildScrollView = widgets_mod.SingleChildScrollView
local RawScrollbar = raw_scrollbar_mod.RawScrollbar
local RenderScrollbarTrack = raw_scrollbar_mod.RenderScrollbarTrack
local Scrollbar = material_scrollbar_mod.Scrollbar
local Theme = material_mod.Theme
local ThemeData = material_mod.ThemeData
local ScrollbarThemeData = material_mod.ScrollbarThemeData
local SizedBox = widgets_mod.SizedBox
local GestureDetector = widgets_mod.GestureDetector
local Align = widgets_mod.Align
local MpInput = mpv_input_mod.MpInput

---@param widget Widget
---@param width  number?
---@param height number?
---@return RenderOwner, WidgetTree
local function mount(widget, width, height)
    local owner = RenderOwner()
    owner:set_viewport(Constraints.tight(width or 300, height or 200))
    local tree = WidgetBinding.ensure_initialized():attach(widget, owner)
    tree:flush_build()
    owner:layout()
    return owner, tree
end

---@param node RenderObject?
---@return RenderScrollbarTrack?
local function find_track(node)
    if node == nil then
        return nil
    end
    if require('elxlibs.std').isinstance(node, RenderScrollbarTrack) then
        return node --[[@as RenderScrollbarTrack]]
    end
    for _, child in ipairs(node:children()) do
        local found = find_track(child)
        if found ~= nil then
            return found
        end
    end
    return nil
end

F.test('RawScrollbar computes thumb geometry, drags smoothly, and jumps on track click', function ()
    local controller = ScrollController()
    local view = RawScrollbar({
        controller = controller,
        thickness = 8,
        track_margin = 2,
        min_thumb_length = 30,
        child = SingleChildScrollView({
            controller = controller,
            smooth_scroll = false,
            child = SizedBox({ width = 300, height = 1000 })
        })
    })
    local owner, tree = mount(view, 300, 200)
    local track = find_track(owner.root)
    F.ok(track ~= nil, 'RenderScrollbarTrack mounted')
    local track_ro = track --[[@as RenderScrollbarTrack]]
    F.eq(track_ro:can_scroll(), true, 'track knows content is scrollable')
    local _, track_len, thumb_pos, thumb_len = track_ro:thumb_geometry()
    F.eq(track_len, 196, 'track_len = 200 - 2*2')
    F.ok(thumb_len >= 30 and thumb_len < 50, 'thumb length proportional and >= min_thumb_length')
    F.eq(thumb_pos, 2, 'thumb starts at top margin')

    -- Click near bottom of track (x = 294, y = 180) jumps controller near bottom.
    local res_down = owner:dispatch_pointer_result(PointerEvent('down', Offset(294, 180), 'left'))
    F.eq(res_down.handled, true, 'track click handled')
    F.eq(res_down.capture, true, 'track click captures pointer for drag')
    F.ok(controller:offset() > 600, 'track click jumped scroll offset toward bottom')

    -- Drag back to top (y = 10) moves offset back to 0.
    owner:dispatch_pointer_result(PointerEvent('move', Offset(294, 10), 'left'))
    F.eq(controller:offset(), 0, 'dragging thumb to top reaches offset 0')
    owner:dispatch_pointer_result(PointerEvent('up', Offset(294, 10), 'left'))
    F.eq(owner:has_pointer_capture(), false, 'capture released on up')

    tree:dispose()
    controller:dispose()
end)

F.test('Material Scrollbar reads ScrollbarThemeData, supports CLEAR, and preserves identity', function ()
    local custom_thumb = Color.rgba255(255, 180, 60, 220)
    local theme_data = ThemeData({
        scrollbar_theme = {
            thumb_color = custom_thumb,
            thickness = 10,
            min_thumb_length = 40,
            thumb_visibility = true
        }
    })
    F.ok(theme_data.scrollbar_theme ~= nil, 'scrollbar_theme normalized')
    local cleared = theme_data:copy_with({ scrollbar_theme = ThemeData.CLEAR })
    F.eq(cleared.scrollbar_theme, nil, 'ThemeData.CLEAR clears scrollbar_theme')

    local controller = ScrollController()
    local widget = Theme({
        data = theme_data,
        child = Scrollbar({
            controller = controller,
            child = SingleChildScrollView({
                controller = controller,
                smooth_scroll = false,
                child = SizedBox({ width = 300, height = 600 })
            })
        })
    })
    local owner, tree = mount(widget, 300, 200)
    local track = find_track(owner.root) --[[@as RenderScrollbarTrack]]
    F.eq(track.thickness, 10, 'Material Scrollbar applied theme thickness')
    F.eq(track.min_thumb_length, 40, 'Material Scrollbar applied theme min_thumb_length')
    F.eq(track.thumb_color, custom_thumb, 'Material Scrollbar applied theme thumb_color')

    local packages = {}
    for _, pkg in ipairs(catalog_mod.collect()) do
        packages[pkg.name] = pkg.exports
    end
    F.eq(widgets_mod.RawScrollbar, RawScrollbar, 'widgets.RawScrollbar identity')
    F.eq(material_mod.Scrollbar, Scrollbar, 'material.Scrollbar identity')
    F.eq(packages['material.theme'].ScrollbarThemeData, ScrollbarThemeData, 'catalog ScrollbarThemeData identity')
    F.eq(packages['widgets.raw_scrollbar'].RawScrollbar, RawScrollbar, 'catalog RawScrollbar identity')
    F.eq(packages['material.scrollbar'].Scrollbar, Scrollbar, 'catalog Scrollbar identity')

    tree:dispose()
    controller:dispose()
end)

F.test(
    'MpInput suppresses window-dragging and cursor-autohide over UI regions and restores on leave/shutdown',
    function ()
        mp_stub.reset()
        local fake = mp_stub.fake
        fake.native_props['window-dragging'] = true
        fake.native_props['cursor-autohide'] = 1000

        local function emit_mouse(x, y, hover)
            local pos = { x = x, y = y, hover = hover }
            fake.mouse = pos
            for _, event in ipairs(fake.events) do
                if event.name == 'mouse-pos' then
                    event.cb('mouse-pos', pos)
                end
            end
        end

        local owner = RenderOwner()
        owner:set_viewport(Constraints.tight(400, 200))
        local tree = WidgetBinding.ensure_initialized():attach(
            Align(GestureDetector(SizedBox({ width = 100, height = 50 }), { on_tap = function () end }), {
                alignment = Offset(0, 0)
            }), owner
        )
        tree:flush_build()
        owner:layout()

        local input = MpInput({
            owner = owner,
            get_viewport = function ()
                return Rect.from_ltwh(0, 0, 400, 200)
            end,
            notify_activity = function () end,
            notify_leave = function () end,
            request_frame = function () end
        })
        input:update_regions()

        -- Hovering outside interactive UI region keeps user's window-dragging and cursor-autohide intact.
        emit_mouse(300, 150, true)
        F.eq(fake.props['window-dragging'], nil, 'window-dragging untouched over background')
        F.eq(fake.props['cursor-autohide'], nil, 'cursor-autohide untouched over background')

        -- Moving into UI region (0..100, 0..50) suppresses both.
        emit_mouse(40, 20, true)
        F.eq(fake.props['window-dragging'], false, 'window-dragging disabled over UI region')
        F.eq(fake.props['cursor-autohide'], 'no', 'cursor-autohide disabled over UI region')

        -- Moving back to background restores original values.
        emit_mouse(250, 150, true)
        F.eq(fake.props['window-dragging'], true, 'window-dragging restored on leaving UI region')
        F.eq(fake.props['cursor-autohide'], '1000', 'cursor-autohide restored on leaving UI region')

        -- Entering UI again then shutting down restores original values cleanly.
        emit_mouse(40, 20, true)
        F.eq(fake.props['window-dragging'], false, 'suppressed again before shutdown')
        input:shutdown()
        F.eq(fake.props['window-dragging'], true, 'window-dragging restored on shutdown')
        F.eq(fake.props['cursor-autohide'], '1000', 'cursor-autohide restored on shutdown')

        tree:dispose()
    end
)
