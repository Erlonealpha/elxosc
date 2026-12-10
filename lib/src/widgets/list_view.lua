-- Lazy virtualized ListView / ListView.builder / ListView.separated.
-- Zero Material, zero mp; delegates mounting/reconciliation/dispose to
-- MultiChildRenderObjectElement over a bounded scroll window.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local controller_mod = require 'src.widgets.scroll_controller'
local scrollable_mod = require 'src.widgets.scrollable'
local list_vp_mod = require 'src.render.list_viewport'

local math = math
local floor = math.floor
local ceil = math.ceil
local max = math.max
local min = math.min
local type = type
local raise = std.raise
local EdgeInsets = geometry.EdgeInsets
local ParentDataWidget = widget_mod.ParentDataWidget
local MultiChildRenderObjectWidget = widget_mod.MultiChildRenderObjectWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local ScrollController = controller_mod.ScrollController
local Scrollable = scrollable_mod.Scrollable
local RenderListViewport = list_vp_mod.RenderListViewport

---@class mod.src.widgets.list_view
local M = {}

local DEFAULT_CACHE_EXTENT = 240
local DEFAULT_ESTIMATED_EXTENT = 40

---@class _ListItemSlotOptions
---@field index integer
---@field child Widget
---@field key   any?

---@class ListItemSlot: ParentDataWidget
---@field index integer
---@overload fun(options: _ListItemSlotOptions): self
local ListItemSlot = std.class.new('ListItemSlot', ParentDataWidget)

---@param options _ListItemSlotOptions
function ListItemSlot:__init(options)
    self.key = options.key
    self.index = options.index
    self.child = options.child
end

---@param render_object RenderObject
function ListItemSlot:apply_parent_data(render_object)
    local parent_data = render_object.parent_data --[[@as any]]
    if parent_data.list_index ~= self.index then
        parent_data.list_index = self.index
        if render_object.parent then
            render_object.parent:mark_needs_layout()
        end
    end
end

---@param render_object RenderObject
function ListItemSlot:clear_parent_data(render_object)
    local parent_data = render_object.parent_data --[[@as any]]
    parent_data.list_index = nil
end

---@class _ListViewportWidgetOptions: _RenderListViewportOptions
---@field children Widget[]
---@field key      any?

---@class ListViewportWidget: MultiChildRenderObjectWidget
---@field options _ListViewportWidgetOptions
---@overload fun(options: _ListViewportWidgetOptions): self
local ListViewportWidget = std.class.new('ListViewportWidget', MultiChildRenderObjectWidget)

---@param options _ListViewportWidgetOptions
function ListViewportWidget:__init(options)
    self.key = options.key
    self.children = options.children or {}
    self.options = options
end

---@return RenderListViewport
function ListViewportWidget:create_render_object()
    return RenderListViewport(self.options)
end

---@param render_object RenderListViewport
function ListViewportWidget:update_render_object(render_object)
    render_object:update_config(self.options)
end

---@alias ListItemBuilder fun(context: BuildContext, index: integer): Widget?

---@class _ListViewOptions
---@field children                 Widget[]?
---@field item_count               integer?
---@field item_builder             ListItemBuilder?
---@field item_extent              number?
---@field estimated_extent         number?
---@field cache_extent             number?
---@field axis                     ScrollAxis?
---@field controller               ScrollController?
---@field padding                  EdgeInsets?
---@field shrink_wrap              boolean?
---@field clip                     boolean?
---@field wheel_step               number?
---@field smooth_scroll            boolean?
---@field smooth_duration          number?
---@field consume_boundary_wheel   boolean?
---@field propagate_boundary_wheel boolean?
---@field key                      any?

---@class _ListViewSeparatedOptions: _ListViewOptions
---@field separator_builder ListItemBuilder

---@class ListView: StatefulWidget
---@field item_count               integer
---@field item_builder             ListItemBuilder
---@field item_extent              number?
---@field estimated_extent         number
---@field cache_extent             number
---@field axis                     ScrollAxis
---@field controller               ScrollController?
---@field padding                  EdgeInsets
---@field shrink_wrap              boolean
---@field clip                     boolean
---@field wheel_step               number?
---@field smooth_scroll            boolean?
---@field smooth_duration          number?
---@field consume_boundary_wheel   boolean?
---@field propagate_boundary_wheel boolean?
---@overload fun(options?: _ListViewOptions): self
local ListView = std.class.new('ListView', StatefulWidget)

---@param options _ListViewOptions?
function ListView:__init(options)
    options = options or {}
    if type(options) ~= 'table' then
        raise(std.TypeError('ListView expects an options table'))
    end
    self.key = options.key
    if options.item_builder ~= nil then
        if type(options.item_builder) ~= 'function' then
            raise(std.TypeError('ListView.item_builder must be a function'))
        end
        self.item_count = max(0, options.item_count or 0)
        self.item_builder = options.item_builder
    else
        local items = options.children or {}
        self.item_count = #items
        self.item_builder = function (_context, index)
            return items[index]
        end
    end
    self.item_extent = options.item_extent
    self.estimated_extent = options.estimated_extent or DEFAULT_ESTIMATED_EXTENT
    local cache = options.cache_extent ~= nil and options.cache_extent or DEFAULT_CACHE_EXTENT
    self.cache_extent = max(0, cache)
    self.axis = options.axis or 'vertical'
    self.controller = options.controller
    self.padding = options.padding or EdgeInsets.zero()
    self.shrink_wrap = options.shrink_wrap == true
    self.clip = options.clip ~= false
    self.wheel_step = options.wheel_step
    self.smooth_scroll = options.smooth_scroll
    self.smooth_duration = options.smooth_duration
    self.consume_boundary_wheel = options.consume_boundary_wheel
    self.propagate_boundary_wheel = options.propagate_boundary_wheel
end

---@param options _ListViewOptions
---@return ListView
function ListView.builder(options)
    if type(options) ~= 'table' or type(options.item_builder) ~= 'function' then
        raise(std.TypeError('ListView.builder expects an options table with item_builder'))
    end
    return ListView(options)
end

---@param options _ListViewSeparatedOptions
---@return ListView
function ListView.separated(options)
    if type(options) ~= 'table' or type(options.item_builder) ~= 'function'
        or type(options.separator_builder) ~= 'function' then
        raise(std.TypeError('ListView.separated expects item_builder and separator_builder'))
    end
    local logical_count = max(0, options.item_count or 0)
    local total = logical_count > 0 and (logical_count * 2 - 1) or 0
    local item_builder = options.item_builder
    local separator_builder = options.separator_builder
    local forwarded = {}
    for name, value in pairs(options) do
        forwarded[name] = value
    end
    forwarded.item_count = total
    forwarded.item_extent = nil
    forwarded.item_builder = function (context, slot_index)
        if slot_index % 2 == 1 then
            return item_builder(context, floor((slot_index + 1) / 2))
        end
        return separator_builder(context, floor(slot_index / 2))
    end
    return ListView(forwarded)
end

---@class ListViewState: State
---@field private _controller     ScrollController
---@field private _owns_ctrl      boolean
---@field private _unsub_ctrl     fun()?
---@field private _window_start   integer
---@field private _window_end     integer
---@field private _viewport_dim   number
---@field private _average_extent number
---@field private _measured       table<integer, number>
---@field private _pending_sync   boolean
---@overload fun(): self
local ListViewState = std.class.new('ListViewState', State)

function ListViewState:__init()
    State.__init(self)
    self._owns_ctrl = false
    self._unsub_ctrl = nil
    self._window_start = 1
    self._window_end = 0
    self._viewport_dim = 0
    self._average_extent = DEFAULT_ESTIMATED_EXTENT
    self._measured = {}
    self._pending_sync = false
end

---@return number
function ListViewState:_leading_padding()
    local widget = self.widget --[[@as ListView]]
    return widget.axis == 'horizontal' and widget.padding.left or widget.padding.top
end

---@param index integer
---@return number
function ListViewState:_extent_for(index)
    local widget = self.widget --[[@as ListView]]
    if widget.item_extent ~= nil then
        return widget.item_extent
    end
    return self._measured[index] or self._average_extent
end

---@param index integer
---@return number
function ListViewState:_offset_for(index)
    local widget = self.widget --[[@as ListView]]
    local leading = self:_leading_padding()
    if index <= 1 then
        return leading
    end
    if widget.item_extent ~= nil then
        return leading + (index - 1) * widget.item_extent
    end
    local sum = leading
    local limit = min(index - 1, widget.item_count)
    for i = 1, limit do
        sum = sum + (self._measured[i] or self._average_extent)
    end
    return sum
end

---@param scroll_offset number
---@param viewport_dim  number
---@return integer start_idx
---@return integer end_idx
function ListViewState:_compute_window(scroll_offset, viewport_dim)
    local widget = self.widget --[[@as ListView]]
    local count = widget.item_count
    if count <= 0 then
        return 1, 0
    end
    if widget.shrink_wrap then
        return 1, count
    end
    local effective_vp = viewport_dim > 0 and viewport_dim or 320
    local cache = widget.cache_extent
    local leading = self:_leading_padding()
    local min_pos = max(0, scroll_offset - cache)
    local max_pos = scroll_offset + effective_vp + cache

    if widget.item_extent ~= nil and widget.item_extent > 0 then
        local first = max(1, floor((min_pos - leading) / widget.item_extent) + 1)
        local last = min(count, ceil((max_pos - leading) / widget.item_extent) + 1)
        return first, max(first, last)
    end

    local cursor = leading
    local first = nil
    local last = count
    local avg = self._average_extent > 0 and self._average_extent or widget.estimated_extent
    for i = 1, count do
        local ext = self._measured[i] or avg
        local next_cursor = cursor + ext
        if first == nil and next_cursor >= min_pos then
            first = i
        end
        if next_cursor >= max_pos then
            last = i
            break
        end
        cursor = next_cursor
    end
    first = first or count
    return first, max(first, min(count, last))
end

function ListViewState:_maybe_shift_window()
    local widget = self.widget --[[@as ListView]]
    if widget.item_count <= 0 then
        if self._window_end ~= 0 then
            self:set_state(function ()
                self._window_start = 1
                self._window_end = 0
            end)
        end
        return
    end
    local offset = self._controller:offset()
    local vp_dim = self._viewport_dim > 0 and self._viewport_dim or self._controller:viewport_dimension()
    local desired_start, desired_end = self:_compute_window(offset, vp_dim)

    -- Visible core range (without cache) must always stay strictly inside [window_start, window_end].
    local vis_start, vis_end
    if widget.item_extent ~= nil and widget.item_extent > 0 then
        local leading = self:_leading_padding()
        local effective_vp = vp_dim > 0 and vp_dim or 320
        vis_start = max(1, floor((max(0, offset) - leading) / widget.item_extent) + 1)
        vis_end = min(widget.item_count, ceil((offset + effective_vp - leading) / widget.item_extent) + 1)
    else
        vis_start, vis_end = desired_start, desired_end
    end

    local needs_shift = self._window_end < self._window_start or self._window_end > widget.item_count
        or vis_start < self._window_start or vis_end > self._window_end
        or (self._window_end - self._window_start) > (desired_end - desired_start + 12)

    if needs_shift and (desired_start ~= self._window_start or desired_end ~= self._window_end) then
        self:set_state(function ()
            self._window_start = desired_start
            self._window_end = desired_end
        end)
    end
end

---@param controller ScrollController
function ListViewState:_attach_controller(controller)
    self._controller = controller
    controller:set_index_resolver(function (index, alignment)
        local widget = self.widget --[[@as ListView]]
        if widget.item_count <= 0 then
            return 0
        end
        local clamped_idx = max(1, min(widget.item_count, floor(index)))
        local item_start = self:_offset_for(clamped_idx)
        local align = alignment or 0
        if align == 0 then
            return item_start
        end
        local item_size = self:_extent_for(clamped_idx)
        local vp = self._viewport_dim > 0 and self._viewport_dim or controller:viewport_dimension()
        return max(0, item_start - (vp - item_size) * align)
    end)
    self._unsub_ctrl = controller:add_listener(function ()
        self:_maybe_shift_window()
    end)
end

function ListViewState:init_state()
    local widget = self.widget --[[@as ListView]]
    local controller = widget.controller or ScrollController()
    self._owns_ctrl = widget.controller == nil
    self._average_extent = widget.item_extent or widget.estimated_extent
    self:_attach_controller(controller)
    self._window_start, self._window_end = self:_compute_window(controller:offset(), 0)
end

---@param old_widget ListView
function ListViewState:did_update_widget(old_widget)
    local widget = self.widget --[[@as ListView]]
    if widget.controller ~= old_widget.controller then
        if self._unsub_ctrl ~= nil then
            self._unsub_ctrl()
            self._unsub_ctrl = nil
        end
        self._controller:set_index_resolver(nil)
        if self._owns_ctrl then
            self._controller:dispose()
        end
        local next_ctrl = widget.controller or ScrollController({ initial_scroll_offset = self._controller:offset() })
        self._owns_ctrl = widget.controller == nil
        self:_attach_controller(next_ctrl)
    end
    if widget.item_count ~= old_widget.item_count or widget.item_extent ~= old_widget.item_extent then
        self._window_start, self._window_end = self:_compute_window(self._controller:offset(), self._viewport_dim)
    end
end

function ListViewState:dispose()
    if self._unsub_ctrl ~= nil then
        self._unsub_ctrl()
        self._unsub_ctrl = nil
    end
    self._controller:set_index_resolver(nil)
    if self._owns_ctrl then
        self._controller:dispose()
    end
end

---@param context BuildContext
---@return Widget
function ListViewState:build(context)
    local widget = self.widget --[[@as ListView]]
    local children = {}
    if widget.item_count > 0 and self._window_end >= self._window_start then
        local first = max(1, min(widget.item_count, self._window_start))
        local last = max(first, min(widget.item_count, self._window_end))
        for index = first, last do
            local built = widget.item_builder(context, index)
            if built ~= nil then
                local slot_key = built.key ~= nil and built.key or ('__lv_idx_' .. tostring(index))
                children[#children + 1] = ListItemSlot({
                    key = slot_key,
                    index = index,
                    child = built
                })
            end
        end
    end

    return Scrollable({
        axis = widget.axis,
        controller = self._controller,
        wheel_step = widget.wheel_step,
        smooth_scroll = widget.smooth_scroll,
        smooth_duration = widget.smooth_duration,
        consume_boundary_wheel = widget.consume_boundary_wheel,
        propagate_boundary_wheel = widget.propagate_boundary_wheel,
        viewport_builder = function (_ctx, position, on_wheel)
            return ListViewportWidget({
                axis = widget.axis,
                scroll_offset = position.pixels,
                clip = widget.clip,
                item_count = widget.item_count,
                item_extent = widget.item_extent,
                estimated_extent = widget.estimated_extent,
                padding = widget.padding,
                shrink_wrap = widget.shrink_wrap,
                on_layout_metrics = function (viewport_dim, content_dim, measured, avg_extent)
                    self._viewport_dim = viewport_dim
                    self._measured = measured
                    self._average_extent = avg_extent
                    position:apply_viewport_dimensions(viewport_dim, content_dim)
                    self:_maybe_shift_window()
                end,
                on_wheel = on_wheel,
                children = children
            })
        end
    })
end

---@return ListViewState
function ListView:create_state()
    return ListViewState()
end

M.ListItemSlot = ListItemSlot
M.ListViewState = ListViewState
M.ListView = ListView

return M
