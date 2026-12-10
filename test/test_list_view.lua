-- Unit tests for lazy virtualized RenderListViewport and ListView / builder / separated.

---@namespace elxosc
---@using elxosc

local F = require 'test.framework'
local std = require 'elxlibs.std'
local render_mod = require 'render'
local widgets_mod = require 'widgets'
local catalog_mod = require 'package_catalog'
local geometry_mod = require 'src.foundation.geometry'
local constraints_mod = require 'src.layout.constraints'
local pointer_event_mod = require 'src.foundation.pointer_event'
local render_owner_mod = require 'src.render.render_owner'
local list_vp_mod = require 'src.render.list_viewport'
local list_view_mod = require 'src.widgets.list_view'

local Offset = geometry_mod.Offset
local Constraints = constraints_mod.Constraints
local PointerEvent = pointer_event_mod.PointerEvent
local RenderOwner = render_owner_mod.RenderOwner
local WidgetBinding = widgets_mod.WidgetBinding
local ScrollController = widgets_mod.ScrollController
local StatefulWidget = widgets_mod.StatefulWidget
local State = widgets_mod.State
local SizedBox = widgets_mod.SizedBox
local GestureDetector = widgets_mod.GestureDetector
local RenderListViewport = list_vp_mod.RenderListViewport
local ListView = list_view_mod.ListView
local ListItemSlot = list_view_mod.ListItemSlot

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
    tree:flush_build()
    owner:layout()
    return owner, tree
end

F.test('ListView.builder virtualizes 1000 items, disposes offscreen state, and supports jump_to_index', function ()
    local live_states = 0
    local disposed_count = 0
    local built_indices = {}
    local clicks = {}

    ---@class TrackedListItem: StatefulWidget
    ---@field index integer
    ---@overload fun(index: integer): self
    local TrackedListItem = std.class.new('TrackedListItem', StatefulWidget)
    function TrackedListItem:__init(index)
        self.key = 'item-' .. tostring(index)
        self.index = index
    end

    ---@class TrackedListItemState: State
    ---@overload fun(): self
    local TrackedListItemState = std.class.new('TrackedListItemState', State)
    function TrackedListItemState:init_state()
        live_states = live_states + 1
    end
    function TrackedListItemState:dispose()
        live_states = live_states - 1
        disposed_count = disposed_count + 1
    end
    function TrackedListItemState:build()
        local w = self.widget --[[@as TrackedListItem]]
        return GestureDetector(SizedBox({ width = 300, height = 40 }), {
            on_tap = function ()
                clicks[#clicks + 1] = w.index
            end
        })
    end
    function TrackedListItem:create_state()
        return TrackedListItemState()
    end

    local controller = ScrollController()
    local list = ListView.builder({
        controller = controller,
        item_count = 1000,
        item_extent = 40,
        cache_extent = 120,
        smooth_scroll = false,
        item_builder = function (_ctx, index)
            built_indices[index] = true
            return TrackedListItem(index)
        end
    })

    local owner, tree = mount(list, 300, 200)
    F.eq(controller:max_scroll_extent(), 39800, '1000 * 40 - 200 = 39800')
    F.ok(live_states > 0 and live_states <= 20, 'only small visible+cache window mounted out of 1000')
    F.eq(built_indices[500], nil, 'item 500 not built before scrolling there')

    -- Click at y = 100 hits item #3 (y = 80..120).
    owner:dispatch_pointer_result(PointerEvent('down', Offset(50, 100), 'left'))
    owner:dispatch_pointer_result(PointerEvent('up', Offset(50, 100), 'left'))
    F.eq(clicks[1], 3, 'click at y=100 hit item 3')

    -- Jump directly to item #500.
    local jumped = controller:jump_to_index(500)
    F.eq(jumped, true, 'jump_to_index succeeded')
    tree:flush_build()
    owner:layout()
    F.eq(controller:offset(), 19960, 'offset positioned at leading edge of item 500')
    F.eq(built_indices[500], true, 'item 500 built after jump')
    F.ok(disposed_count > 0, 'offscreen items near top disposed after jumping to 500')
    F.ok(live_states > 0 and live_states <= 25, 'live states remain bounded after jump')

    -- Click at y = 20 hits item #500.
    owner:dispatch_pointer_result(PointerEvent('down', Offset(50, 20), 'left'))
    owner:dispatch_pointer_result(PointerEvent('up', Offset(50, 20), 'left'))
    F.eq(clicks[2], 500, 'click at y=20 after jump_to_index(500) hit item 500')

    tree:dispose()
    F.eq(live_states, 0, 'all item states disposed cleanly on tree dispose')
    controller:dispose()
end)

F.test('ListView supports variable-height items, ListView.separated, and unbounded-constraint guard', function ()
    local controller = ScrollController()
    local sep_list = ListView.separated({
        controller = controller,
        item_count = 30,
        cache_extent = 80,
        smooth_scroll = false,
        item_builder = function (_ctx, idx)
            local h = (idx % 2 == 0) and 60 or 30
            return SizedBox({ key = 'var-' .. tostring(idx), width = 200, height = h })
        end,
        separator_builder = function (_ctx, idx)
            return SizedBox({ key = 'sep-' .. tostring(idx), width = 200, height = 2 })
        end
    })
    local owner, tree = mount(sep_list, 200, 150)
    F.ok(controller:max_scroll_extent() > 500, 'separated variable-height list computed scrollable extent')
    tree:dispose()
    controller:dispose()

    -- Unbounded main axis without shrink_wrap must raise ValueError.
    local bad_owner = RenderOwner()
    bad_owner:set_viewport(Constraints(0, 200, 0, math.huge))
    local bad_tree = WidgetBinding.ensure_initialized():attach(ListView.builder({
            item_count = 10,
            item_extent = 30,
            item_builder = function (_ctx, i)
                return SizedBox({ key = 'u-' .. tostring(i), width = 200, height = 30 })
            end
        }), bad_owner)
    bad_tree:flush_build()
    local ok = pcall(function ()
        bad_owner:layout()
    end)
    F.eq(ok, false, 'unbounded ListView without shrink_wrap raises error')
    bad_tree:dispose()

    -- shrink_wrap = true returns finite size under unbounded main axis.
    local sw_owner = RenderOwner()
    sw_owner:set_viewport(Constraints(0, 200, 0, math.huge))
    local sw_tree = WidgetBinding.ensure_initialized():attach(ListView({
            shrink_wrap = true,
            item_extent = 25,
            children = {
                SizedBox({ width = 200, height = 25 }),
                SizedBox({ width = 200, height = 25 }),
                SizedBox({ width = 200, height = 25 })
            }
        }), sw_owner)
    sw_tree:flush_build()
    sw_owner:layout()
    local sw_root = sw_owner.root --[[@as RenderObject]]
    F.eq(sw_root.size.height, 75, 'shrink_wrap ListView returns finite total height 75')
    sw_tree:dispose()
end)

F.test('SR-3 ListView modules preserve direct, collector, and catalog identity', function ()
    local packages = {}
    for _, pkg in ipairs(catalog_mod.collect()) do
        packages[pkg.name] = pkg.exports
    end
    F.eq(render_mod.RenderListViewport, RenderListViewport, 'render.RenderListViewport identity')
    F.eq(packages['render.list_viewport'].RenderListViewport, RenderListViewport, 'catalog RenderListViewport identity')
    F.eq(widgets_mod.ListView, ListView, 'widgets.ListView identity')
    F.eq(widgets_mod.ListItemSlot, ListItemSlot, 'widgets.ListItemSlot identity')
    F.eq(packages['widgets.list_view'].ListView, ListView, 'catalog ListView identity')
end)

F.test('Demo ScrollableShowcase mounts cleanly with Scrollbar and 1000-item ListView', function ()
    local mp_stub = require 'test.mp_stub'
    mp_stub.reset()
    local demo_mod = require 'demo'
    local owner, tree = mount(demo_mod.ScrollableShowcase({ on_back = function () end }), 960, 540)
    F.ok(owner.root ~= nil, 'ScrollableShowcase mounted and laid out cleanly')
    tree:dispose()
end)
