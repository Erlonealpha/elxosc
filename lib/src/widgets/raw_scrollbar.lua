-- Unstyled interactive scrollbar overlay (zero Material, zero mp).

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local color_mod = require 'src.foundation.color'
local geometry = require 'src.foundation.geometry'
local paint_mod = require 'src.painting.paint'
local render_object_mod = require 'src.render.render_object'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local stack_mod = require 'src.widgets.stack'
local positioned_mod = require 'src.widgets.positioned'
local controller_mod = require 'src.widgets.scroll_controller'
local scrollable_mod = require 'src.widgets.scrollable'

local math = math
local max = math.max
local min = math.min
local type = type
local raise = std.raise
local Color = color_mod.Color
local Size = geometry.Size
local Rect = geometry.Rect
local Paint = paint_mod.Paint
local Style = paint_mod.Style
local RenderObject = render_object_mod.RenderObject
local LeafRenderObjectWidget = widget_mod.LeafRenderObjectWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local Stack = stack_mod.Stack
local Positioned = positioned_mod.Positioned
local ScrollController = controller_mod.ScrollController
local Scrollable = scrollable_mod.Scrollable

---@class mod.src.widgets.raw_scrollbar
local M = {}

local DEFAULT_THUMB_COLOR = Color.rgba255(180, 195, 215, 165)
local DEFAULT_THUMB_HOVER_COLOR = Color.rgba255(210, 224, 245, 220)
local DEFAULT_THUMB_PRESSED_COLOR = Color.rgba255(235, 244, 255, 245)
local DEFAULT_TRACK_COLOR = Color.rgba255(255, 255, 255, 24)

---@class _RenderScrollbarTrackOptions
---@field axis                ScrollAxis?
---@field thickness           number?
---@field radius              number?
---@field min_thumb_length    number?
---@field track_margin        number?
---@field thumb_color         Color?
---@field thumb_hover_color   Color?
---@field thumb_pressed_color Color?
---@field track_color         Color?
---@field thumb_visibility    boolean?
---@field pixels              number?
---@field max_scroll_extent   number?
---@field viewport_dimension  number?
---@field on_scroll_to        (fun(pixels: number))?

---@class RenderScrollbarTrack: RenderObject
---@field axis                 ScrollAxis
---@field thickness            number
---@field radius               number
---@field min_thumb_length     number
---@field track_margin         number
---@field thumb_color          Color
---@field thumb_hover_color    Color
---@field thumb_pressed_color  Color
---@field track_color          Color?
---@field thumb_visibility     boolean
---@field pixels               number
---@field max_scroll_extent    number
---@field viewport_dimension   number
---@field on_scroll_to         (fun(pixels: number))?
---@field private _hovered     boolean
---@field private _dragging    boolean
---@field private _drag_anchor number
---@overload fun(options?: _RenderScrollbarTrackOptions): self
local RenderScrollbarTrack = std.class.new('RenderScrollbarTrack', RenderObject)

---@param options _RenderScrollbarTrackOptions?
function RenderScrollbarTrack:__init(options)
    RenderObject.__init(self)
    options = options or {}
    self.axis = options.axis or 'vertical'
    self.thickness = options.thickness or 6
    self.radius = options.radius or 3
    self.min_thumb_length = options.min_thumb_length or 28
    self.track_margin = options.track_margin or 2
    self.thumb_color = options.thumb_color or DEFAULT_THUMB_COLOR
    self.thumb_hover_color = options.thumb_hover_color or DEFAULT_THUMB_HOVER_COLOR
    self.thumb_pressed_color = options.thumb_pressed_color or DEFAULT_THUMB_PRESSED_COLOR
    self.track_color = options.track_color
    self.thumb_visibility = options.thumb_visibility ~= false
    self.pixels = options.pixels or 0
    self.max_scroll_extent = options.max_scroll_extent or 0
    self.viewport_dimension = options.viewport_dimension or 0
    self.on_scroll_to = options.on_scroll_to
    self._hovered = false
    self._dragging = false
    self._drag_anchor = 0
end

---@return boolean
function RenderScrollbarTrack:can_scroll()
    return self.max_scroll_extent > 0 and self.viewport_dimension > 0
end

---@return number track_start
---@return number track_len
---@return number thumb_pos
---@return number thumb_len
function RenderScrollbarTrack:thumb_geometry()
    local main_size = self.axis == 'horizontal' and self.size.width or self.size.height
    local margin = min(self.track_margin, main_size * 0.25)
    local track_len = max(0, main_size - margin * 2)
    if not self:can_scroll() or track_len <= 0 then
        return margin, track_len, margin, 0
    end
    local total = self.viewport_dimension + self.max_scroll_extent
    local ratio = total > 0 and (self.viewport_dimension / total) or 1
    local min_len = min(self.min_thumb_length, track_len)
    local thumb_len = max(min_len, min(track_len, track_len * ratio))
    local scrollable = max(0, track_len - thumb_len)
    local fraction = max(0, min(1, self.pixels / self.max_scroll_extent))
    local thumb_pos = margin + fraction * scrollable
    return margin, track_len, thumb_pos, thumb_len
end

---@param pixels             number
---@param max_scroll_extent  number
---@param viewport_dimension number
function RenderScrollbarTrack:set_metrics(pixels, max_scroll_extent, viewport_dimension)
    local was_scrollable = self:can_scroll()
    local changed = self.pixels ~= pixels or self.max_scroll_extent ~= max_scroll_extent
        or self.viewport_dimension ~= viewport_dimension
    self.pixels = pixels
    self.max_scroll_extent = max(0, max_scroll_extent)
    self.viewport_dimension = max(0, viewport_dimension)
    local is_scrollable = self:can_scroll()
    if not is_scrollable and self._dragging then
        self._dragging = false
    end
    if was_scrollable ~= is_scrollable then
        self:mark_needs_input()
    end
    if changed then
        self:mark_needs_paint()
    end
end

---@param options _RenderScrollbarTrackOptions
function RenderScrollbarTrack:update_style(options)
    local layout_dirty = self.axis ~= (options.axis or 'vertical') or self.thickness ~= (options.thickness or 6)
    self.axis = options.axis or 'vertical'
    self.thickness = options.thickness or 6
    self.radius = options.radius or 3
    self.min_thumb_length = options.min_thumb_length or 28
    self.track_margin = options.track_margin or 2
    self.thumb_color = options.thumb_color or DEFAULT_THUMB_COLOR
    self.thumb_hover_color = options.thumb_hover_color or DEFAULT_THUMB_HOVER_COLOR
    self.thumb_pressed_color = options.thumb_pressed_color or DEFAULT_THUMB_PRESSED_COLOR
    self.track_color = options.track_color
    self.thumb_visibility = options.thumb_visibility ~= false
    self.on_scroll_to = options.on_scroll_to
    if layout_dirty then
        self:mark_needs_layout()
        self:mark_needs_input()
    else
        self:mark_needs_paint()
    end
end

---@param constraints Constraints
function RenderScrollbarTrack:__perform_layout(constraints)
    local cross = self.thickness + self.track_margin * 2
    if self.axis == 'horizontal' then
        local width = constraints.max_width < math.huge and constraints.max_width or constraints.min_width
        self.size = constraints:constrain_size(Size(width, cross))
    else
        local height = constraints.max_height < math.huge and constraints.max_height or constraints.min_height
        self.size = constraints:constrain_size(Size(cross, height))
    end
end

---@param canvas PaintingContext
---@param offset Offset
function RenderScrollbarTrack:__paint(canvas, offset)
    if not self:can_scroll() then
        return
    end
    if not self.thumb_visibility and not self._hovered and not self._dragging then
        return
    end
    local margin, track_len, thumb_pos, thumb_len = self:thumb_geometry()
    if thumb_len <= 0 then
        return
    end

    if self.track_color ~= nil and track_len > 0 then
        local track_rect
        if self.axis == 'horizontal' then
            local y = offset.y + (self.size.height - self.thickness) * 0.5
            track_rect = Rect.from_ltwh(offset.x + margin, y, track_len, self.thickness)
        else
            local x = offset.x + (self.size.width - self.thickness) * 0.5
            track_rect = Rect.from_ltwh(x, offset.y + margin, self.thickness, track_len)
        end
        canvas.canvas:draw_rrect(track_rect, self.radius, Paint(self.track_color, Style.FILL))
    end

    local color = self.thumb_color
    if self._dragging then
        color = self.thumb_pressed_color
    elseif self._hovered then
        color = self.thumb_hover_color
    end
    local thumb_rect
    if self.axis == 'horizontal' then
        local y = offset.y + (self.size.height - self.thickness) * 0.5
        thumb_rect = Rect.from_ltwh(offset.x + thumb_pos, y, thumb_len, self.thickness)
    else
        local x = offset.x + (self.size.width - self.thickness) * 0.5
        thumb_rect = Rect.from_ltwh(x, offset.y + thumb_pos, self.thickness, thumb_len)
    end
    canvas.canvas:draw_rrect(thumb_rect, self.radius, Paint(color, Style.FILL))
end

---@param event PointerEvents
---@return boolean
function RenderScrollbarTrack:wants_pointer(event)
    if not self:can_scroll() then
        return false
    end
    return event == 'down' or event == 'up' or event == 'move'
end

---@param thumb_start number
function RenderScrollbarTrack:_scroll_to_thumb_pos(thumb_start)
    if not self:can_scroll() or self.on_scroll_to == nil then
        return
    end
    local margin, track_len, _, thumb_len = self:thumb_geometry()
    local scrollable = max(0, track_len - thumb_len)
    if scrollable <= 0 then
        self.on_scroll_to(0)
        return
    end
    local clamped_pos = max(0, min(scrollable, thumb_start - margin))
    self.on_scroll_to((clamped_pos / scrollable) * self.max_scroll_extent)
end

---@param event PointerEvent
---@param point Offset?
---@return boolean | DispatchResult?
function RenderScrollbarTrack:on_pointer_event(event, point)
    if not self:can_scroll() then
        return false
    end
    local kind = event.type
    if kind == 'enter' then
        if not self._hovered then
            self._hovered = true
            self:mark_needs_paint()
        end
        return false
    elseif kind == 'leave' then
        if self._hovered then
            self._hovered = false
            self:mark_needs_paint()
        end
        return false
    elseif kind == 'cancel' then
        if self._dragging then
            self._dragging = false
            self:mark_needs_paint()
        end
        return true
    elseif kind == 'down' then
        if event.button ~= nil and event.button ~= 'left' then
            return false
        end
        if point == nil then
            return false
        end
        local coord = self.axis == 'horizontal' and point.x or point.y
        local _, _, thumb_pos, thumb_len = self:thumb_geometry()
        if coord >= thumb_pos and coord <= thumb_pos + thumb_len then
            self._drag_anchor = coord - thumb_pos
        else
            self._drag_anchor = thumb_len * 0.5
            self:_scroll_to_thumb_pos(coord - self._drag_anchor)
        end
        self._dragging = true
        self:mark_needs_paint()
        return { handled = true, capture = true, stop_propagation = true }
    elseif kind == 'move' then
        if not self._dragging then
            return false
        end
        local local_point = point
        if local_point == nil and event.point ~= nil and self.owner and self.owner.root then
            local tf = self:paint_transform_to(self.owner.root)
            local inv = tf and tf:inverse()
            if inv then
                local_point = inv:transform_point(event.point)
            end
        end
        if local_point ~= nil then
            local coord = self.axis == 'horizontal' and local_point.x or local_point.y
            self:_scroll_to_thumb_pos(coord - self._drag_anchor)
        end
        return { handled = true, capture = true, stop_propagation = true }
    elseif kind == 'up' then
        if not self._dragging then
            return false
        end
        self._dragging = false
        self:mark_needs_paint()
        return { handled = true, capture = false, stop_propagation = true }
    end
    return false
end

---@class ScrollbarTrackWidget: LeafRenderObjectWidget
---@field options _RenderScrollbarTrackOptions
---@overload fun(options: _RenderScrollbarTrackOptions, key?: any): self
local ScrollbarTrackWidget = std.class.new('ScrollbarTrackWidget', LeafRenderObjectWidget)

---@param options _RenderScrollbarTrackOptions
---@param key     any?
function ScrollbarTrackWidget:__init(options, key)
    self.key = key
    self.options = options
end

---@return RenderScrollbarTrack
function ScrollbarTrackWidget:create_render_object()
    return RenderScrollbarTrack(self.options)
end

---@param render_object RenderScrollbarTrack
function ScrollbarTrackWidget:update_render_object(render_object)
    render_object:update_style(self.options)
    render_object:set_metrics(
        self.options.pixels or 0, self.options.max_scroll_extent or 0, self.options.viewport_dimension or 0
    )
end

---@class _RawScrollbarOptions
---@field child               Widget
---@field controller          ScrollController?
---@field axis                ScrollAxis?
---@field thickness           number?
---@field radius              number?
---@field min_thumb_length    number?
---@field track_margin        number?
---@field thumb_color         Color?
---@field thumb_hover_color   Color?
---@field thumb_pressed_color Color?
---@field track_color         Color?
---@field thumb_visibility    boolean?
---@field key                 any?

---@class RawScrollbar: StatefulWidget
---@field child               Widget
---@field controller          ScrollController?
---@field axis                ScrollAxis
---@field thickness           number
---@field radius              number
---@field min_thumb_length    number
---@field track_margin        number
---@field thumb_color         Color
---@field thumb_hover_color   Color
---@field thumb_pressed_color Color
---@field track_color         Color?
---@field thumb_visibility    boolean
---@overload fun(options: _RawScrollbarOptions): self
local RawScrollbar = std.class.new('RawScrollbar', StatefulWidget)

---@param options _RawScrollbarOptions
function RawScrollbar:__init(options)
    if type(options) ~= 'table' or options.child == nil then
        raise(std.TypeError('RawScrollbar expects an options table with child'))
    end
    if options.controller ~= nil and not std.isinstance(options.controller, ScrollController) then
        raise(std.TypeError('RawScrollbar.controller must be a ScrollController'))
    end
    self.key = options.key
    self.child = options.child
    self.controller = options.controller
    self.axis = options.axis or 'vertical'
    self.thickness = options.thickness or 6
    self.radius = options.radius or (self.thickness * 0.5)
    self.min_thumb_length = options.min_thumb_length or 28
    self.track_margin = options.track_margin or 2
    self.thumb_color = options.thumb_color or DEFAULT_THUMB_COLOR
    self.thumb_hover_color = options.thumb_hover_color or DEFAULT_THUMB_HOVER_COLOR
    self.thumb_pressed_color = options.thumb_pressed_color or DEFAULT_THUMB_PRESSED_COLOR
    self.track_color = options.track_color == nil and DEFAULT_TRACK_COLOR or options.track_color
    self.thumb_visibility = options.thumb_visibility ~= false
end

---@class RawScrollbarState: State
---@field private _controller   ScrollController?
---@field private _unsub        fun()?
---@field private _track_render RenderScrollbarTrack?
---@overload fun(): self
local RawScrollbarState = std.class.new('RawScrollbarState', State)

function RawScrollbarState:__init()
    State.__init(self)
    self._controller = nil
    self._unsub = nil
    self._track_render = nil
end

function RawScrollbarState:_detach()
    if self._unsub ~= nil then
        self._unsub()
        self._unsub = nil
    end
    self._controller = nil
end

---@return RenderScrollbarTrack?
function RawScrollbarState:_find_track_render()
    local root = self.context and self.context:first_render_object()
    if root == nil then
        return nil
    end
    local children = root:children()
    local candidate = children[2]
    if candidate ~= nil and std.isinstance(candidate, RenderScrollbarTrack) then
        return candidate --[[@as RenderScrollbarTrack]]
    end
    return nil
end

function RawScrollbarState:_sync_track()
    local track = self:_find_track_render()
    if track == nil or self._controller == nil then
        return
    end
    local pos = self._controller:maybe_position()
    if pos ~= nil then
        track:set_metrics(pos.pixels, pos.max_scroll_extent, pos.viewport_dimension)
    else
        track:set_metrics(0, 0, 0)
    end
end

---@param controller ScrollController?
function RawScrollbarState:_attach(controller)
    if self._controller == controller then
        return
    end
    self:_detach()
    self._controller = controller
    if controller ~= nil then
        self._unsub = controller:add_listener(function ()
            self:_sync_track()
        end)
    end
end

function RawScrollbarState:init_state()
    local widget = self.widget --[[@as RawScrollbar]]
    self:_attach(widget.controller)
end

---@param _old_widget RawScrollbar
function RawScrollbarState:did_update_widget(_old_widget)
    local widget = self.widget --[[@as RawScrollbar]]
    if widget.controller ~= nil then
        self:_attach(widget.controller)
    end
end

function RawScrollbarState:dispose()
    self:_detach()
end

---@param context BuildContext
---@return Widget
function RawScrollbarState:build(context)
    local widget = self.widget --[[@as RawScrollbar]]
    local controller = widget.controller
    if controller == nil then
        local scrollable = Scrollable.maybe_of(context)
        if scrollable ~= nil then
            controller = (scrollable --[[@as any]])._controller
        end
    end
    self:_attach(controller)
    local pos = controller and controller:maybe_position() or nil
    local bar_cross = widget.thickness + widget.track_margin * 2
    local track_widget = ScrollbarTrackWidget({
        axis = widget.axis,
        thickness = widget.thickness,
        radius = widget.radius,
        min_thumb_length = widget.min_thumb_length,
        track_margin = widget.track_margin,
        thumb_color = widget.thumb_color,
        thumb_hover_color = widget.thumb_hover_color,
        thumb_pressed_color = widget.thumb_pressed_color,
        track_color = widget.track_color,
        thumb_visibility = widget.thumb_visibility,
        pixels = pos and pos.pixels or 0,
        max_scroll_extent = pos and pos.max_scroll_extent or 0,
        viewport_dimension = pos and pos.viewport_dimension or 0,
        on_scroll_to = function (target_pixels)
            if self._controller ~= nil then
                self._controller:jump_to(target_pixels)
            end
        end
    })

    local positioned
    if widget.axis == 'horizontal' then
        positioned = Positioned({
            left = 0,
            right = 0,
            bottom = 0,
            height = bar_cross,
            child = track_widget
        })
    else
        positioned = Positioned({
            top = 0,
            bottom = 0,
            right = 0,
            width = bar_cross,
            child = track_widget
        })
    end
    return Stack({
        children = { widget.child, positioned }
    })
end

---@return RawScrollbarState
function RawScrollbar:create_state()
    return RawScrollbarState()
end

M.RenderScrollbarTrack = RenderScrollbarTrack
M.RawScrollbarState = RawScrollbarState
M.RawScrollbar = RawScrollbar

return M
