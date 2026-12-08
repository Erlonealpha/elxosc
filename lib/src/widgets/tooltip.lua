-- Host-independent hover tooltip. Its anchor owns input and State while the
-- nearest Overlay owns the floating paint position.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local text_style_mod = require 'src.text.text_style'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local gesture_mod = require 'src.widgets.gesture_detector'
local custom_paint_mod = require 'src.widgets.custom_paint'
local stack_mod = require 'src.widgets.stack'
local positioned_mod = require 'src.widgets.positioned'
local text_layout_mod = require 'src.text.text_layout'
local ambient_mod = require 'src.widgets.ambient'
local text_paint_mod = require 'src.painting.text_paint'
local anchor_mod = require 'src.foundation.anchor'
local overlay_mod = require 'src.widgets.overlay'
local render_paint_mod = require 'src.render.custom_paint'

local assert = assert
local error = error
local math = math
local pcall = pcall
local rawequal = rawequal
local type = type

local Offset = geometry.Offset
local Rect = geometry.Rect
local TextStyle = text_style_mod.TextStyle
local GestureDetector = gesture_mod.GestureDetector
local CustomPaint = custom_paint_mod.CustomPaint
local Stack = stack_mod.Stack
local Positioned = positioned_mod.Positioned
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local max = math.max
local raise = std.raise

---@class mod.src.widgets.tooltip
local M = {}
local default_style = TextStyle({ wrap = false })

---@class TooltipGroup
---@field generation integer?
---@field hover      TooltipState?
---@field active     table<TooltipState, true>

---@type table<RenderOwner, TooltipGroup>
local groups = setmetatable({}, { __mode = 'kv' })

---@param owner RenderOwner
---@return TooltipGroup
local function group_for(owner)
    local group = groups[owner]
    if not group then
        group = { active = {} }
        groups[owner] = group
    end
    return group
end

---@param value        number?
---@param name         string
---@param non_negative boolean?
---@return number?
local function coordinate(value, name, non_negative)
    if value ~= nil
        and (type(value) ~= 'number' or value ~= value
            or value == math.huge or value == -math.huge
            or non_negative and value < 0) then
        raise(std.ValueError('Tooltip.' .. name .. ' must be finite' .. (non_negative and ' and non-negative' or '')))
    end
    return value
end

---@class _TooltipOptions
---@field child              Widget?
---@field text               string?
---@field disabled_text      string?
---@field text_for_point     (fun(point: Offset): string?)?
---@field enabled            boolean?
---@field style              TextStyle?
---@field offset_x           number?
---@field offset_y           number?
---@field follow_pointer     boolean?
---@field bounds_width       number?
---@field bounds_height      number?
---@field anchor_left        number?
---@field anchor_top         number?
---@field anchor_width       number?
---@field anchor_height      number?
---@field margin             number?
---@field gap                number?
---@field show_delay         number?                                                              seconds before hover display
---@field position_for_point (fun(point: Offset, label: string?): number?)?
---@field expand             number?
---@field on_hover_point     fun(point: Offset, label: string?)?
---@field on_hover_leave     fun()?
---@field hover_enabled      (fun(context: BuildContext): boolean)?
---@field paint_for_point    (fun(canvas: Canvas, offset: Offset, point: Offset, label: string))?
---@field width_for_text     (fun(layout: TextLayout, label: string, style: TextStyle): number)?  optional stable visual width
---@field key                any?

---@class Tooltip: StatefulWidget
---@field child              Widget?
---@field text               string
---@field disabled_text      string
---@field text_for_point     (fun(point: Offset): string?)?
---@field enabled            boolean
---@field style              TextStyle
---@field offset_x           number
---@field offset_y           number
---@field follow_pointer     boolean
---@field bounds_width       number?
---@field bounds_height      number?
---@field anchor_left        number?
---@field anchor_top         number?
---@field anchor_width       number?
---@field anchor_height      number?
---@field margin             number
---@field gap                number
---@field show_delay         number
---@field position_for_point (fun(point: Offset, label: string?): number?)?
---@field expand             number
---@field on_hover_point     fun(point: Offset, label: string?)?
---@field on_hover_leave     fun()?
---@field hover_enabled      (fun(context: BuildContext): boolean)?
---@field paint_for_point    (fun(canvas: Canvas, offset: Offset, point: Offset, label: string))?
---@field width_for_text     (fun(layout: TextLayout, label: string, style: TextStyle): number)?
---@overload fun(options?: _TooltipOptions): self
local Tooltip = std.class.new('Tooltip', StatefulWidget)

---@param options _TooltipOptions?
function Tooltip:__init(options)
    options = options or {}
    self.key = options.key
    self.child = options.child
    self.text = options.text or ''
    self.disabled_text = options.disabled_text or ''
    self.text_for_point = options.text_for_point
    self.enabled = options.enabled ~= false
    self.style = options.style or default_style
    self.offset_x = coordinate(options.offset_x or 0, 'offset_x')
    self.offset_y = coordinate(options.offset_y or 0, 'offset_y')
    self.follow_pointer = options.follow_pointer == true
    self.bounds_width = coordinate(options.bounds_width, 'bounds_width', true)
    self.bounds_height = coordinate(options.bounds_height, 'bounds_height', true)
    self.anchor_left = coordinate(options.anchor_left, 'anchor_left')
    self.anchor_top = coordinate(options.anchor_top, 'anchor_top')
    self.anchor_width = coordinate(options.anchor_width, 'anchor_width', true)
    self.anchor_height = coordinate(options.anchor_height, 'anchor_height', true)
    self.margin = coordinate(options.margin == nil and 12 or options.margin, 'margin', true)
    self.gap = coordinate(options.gap == nil and 0 or options.gap, 'gap', true)
    self.show_delay = coordinate(options.show_delay or 0, 'show_delay', true)
    self.position_for_point = options.position_for_point
    self.expand = coordinate(options.expand or 0, 'expand', true)
    self.on_hover_point = options.on_hover_point
    self.on_hover_leave = options.on_hover_leave
    self.hover_enabled = options.hover_enabled
    if self.hover_enabled ~= nil and type(self.hover_enabled) ~= 'function' then
        raise(std.TypeError('Tooltip.hover_enabled must be a function'))
    end
    self.paint_for_point = options.paint_for_point
    self.width_for_text = options.width_for_text
    if self.width_for_text ~= nil and type(self.width_for_text) ~= 'function' then
        raise(std.TypeError('Tooltip.width_for_text must be a function'))
    end
end

---@class TooltipState: State
---@field hovered           boolean
---@field hover_label       string
---@field hover_point       Offset?
---@field _paragraph        Paragraph?
---@field _paragraph_label  string?
---@field _paragraph_style  TextStyle?
---@field _text_layout      TextLayout?
---@field _text_generation  integer?
---@field _hover_enabled    boolean
---@field _prepare_callback fun()
---@field _prepare_owner    RenderOwner?
---@field _paragraph_width  number?
---@field _paragraph_bounds number?
---@field _overlay          OverlayState?
---@field _target           RenderOverlayStack?
---@field _portal           OverlayPortal?
---@field _pending_anchor   RenderObject?
---@field _elapsed          number
---@field _group            TooltipGroup?
---@field _pending          boolean
---@field _suppressed       boolean
---@field _pointer_inside   boolean
---@field _manual           boolean
---@field _ticker           Ticker?
---@overload fun(): self
local TooltipState = std.class.new('TooltipState', State)

function TooltipState:init_state()
    self.hovered = false
    self.hover_label = ''
    self.hover_point = nil
    self._hover_enabled = true
    self._pending = false
    self._elapsed = 0
    self._suppressed = false
    self._pointer_inside = false
    self._manual = false
    self._paragraph_bounds = nil
    self._prepare_callback = function ()
        self:_prepare_text()
    end
    self:refresh_hover_visibility()
end

function TooltipState:did_change_dependencies()
    local scope = ambient_mod.TextLayoutScope.maybe_of(assert(self.context))
    local layout = scope and scope.layout or text_layout_mod.get_default()
    local generation = scope and scope.generation or 0
    if not rawequal(self._text_layout, layout) or self._text_generation ~= generation then
        self._text_layout = layout
        self._text_generation = generation
        self._paragraph = nil
        self:_invalidate_paint()
    end
end

-- Upper layers can cancel hover resources without changing child input capture.
function TooltipState:refresh_hover_visibility()
    local widget = self.widget --[[@as Tooltip]]
    local visible = not widget.hover_enabled or widget.hover_enabled(assert(self.context))
    self._hover_enabled = visible
    if not visible then
        self:_clear_hover()
    end
end

---@return boolean
function TooltipState:_hover_allowed()
    return self._hover_enabled
end

---@param old_widget StatefulWidget
function TooltipState:did_update_widget(old_widget)
    local old = old_widget --[[@as Tooltip]]
    local widget = self.widget --[[@as Tooltip]]
    if self.hovered and old.on_hover_point and not widget.on_hover_point then
        self:_clear_hover(old)
    end
    self:refresh_hover_visibility()
    if old.width_for_text ~= widget.width_for_text then
        self._paragraph = nil
    end
    if old.bounds_width ~= widget.bounds_width or old.margin ~= widget.margin then
        self._paragraph = nil
    end
    self:_invalidate_paint()
end

---@return string
function TooltipState:_label()
    local widget = self.widget --[[@as Tooltip]]
    if widget.text_for_point and self.hover_label ~= '' then
        return self.hover_label
    end
    if widget.enabled then
        return widget.text
    end
    return widget.disabled_text ~= '' and widget.disabled_text or widget.text
end

function TooltipState:dispose()
    self:_clear_hover(nil, true)
    if self._prepare_owner then
        self._prepare_owner:cancel_prepare(self._prepare_callback)
    end
    self._prepare_owner = nil
end

---@return number, number, number?, number?
function TooltipState:_resolve_frame()
    local widget = self.widget --[[@as Tooltip]]
    local auto_left, auto_top, auto_width, auto_height
    local portal = self._portal
    local overlay = self._target
    if portal and overlay and portal.anchor then
        local transform = portal.anchor:paint_transform_to(overlay)
        if transform and transform.a > 0 and transform.d > 0 then
            auto_left = transform.tx / transform.a
            auto_top = transform.ty / transform.d
            auto_width = overlay.size.width / transform.a
            auto_height = overlay.size.height / transform.d
        end
    end
    local anchor_left = widget.anchor_left ~= nil and widget.anchor_left or auto_left or 0
    local anchor_top = widget.anchor_top ~= nil and widget.anchor_top or auto_top or 0
    local bounds_width = widget.bounds_width ~= nil and widget.bounds_width or auto_width
    local bounds_height = widget.bounds_height ~= nil and widget.bounds_height or auto_height
    return anchor_left, anchor_top, bounds_width, bounds_height
end

---@return number
function TooltipState:_effective_bounds()
    local widget = self.widget --[[@as Tooltip]]
    local _, _, bounds_width = self:_resolve_frame()
    return bounds_width and max(0, bounds_width - widget.margin * 2) or math.huge
end

---@param anchor RenderObject
function TooltipState:_publish(anchor)
    local overlay = self._overlay
    local target = overlay and overlay.context and overlay.context:first_render_object() --[[@as RenderOverlayStack?]]
    if not target then
        return
    end
    local source = anchor
    while source.parent and source.parent ~= target do
        source = source.parent
    end
    if source.parent ~= target then
        return
    end
    local content = render_paint_mod.RenderCustomPaint(function (canvas, offset)
        self:_paint_tooltip(canvas, offset, anchor.size)
    end)
    content.is_repaint_boundary = true
    local portal = { anchor = anchor, source = source, content = content }
    self._target, self._portal = target, portal
    target:show_portal(portal)
end

function TooltipState:_remove_portal()
    if self._target and self._portal then
        self._target:hide_portal(self._portal)
    end
    self._target, self._portal = nil, nil
end

---@param anchor RenderObject
function TooltipState:_show(anchor)
    local was_pending = self._pending
    self._pending = false
    self._pending_anchor = nil
    if self._ticker then
        self._ticker:stop()
    end
    if not self.hovered then
        self.hovered = true
        self:_publish(anchor)
    end
    local widget = self.widget --[[@as Tooltip]]
    if was_pending and self.hover_point and widget.on_hover_point then
        widget.on_hover_point(self.hover_point, widget.text_for_point and self.hover_label or nil)
    end
    self:_invalidate_paint()
end

---@param anchor RenderObject
function TooltipState:_start_hover(anchor)
    local widget = self.widget --[[@as Tooltip]]
    local context = self.context
    if widget.show_delay <= 0 or not (context and context.owner and context.owner.scheduler) then
        self:_show(anchor)
        return
    end
    self._pending = true
    self._pending_anchor = anchor
    self._elapsed = 0
    if not self._ticker then
        self._ticker = self:create_ticker(function (dt)
            local pending = self._pending_anchor
            if not pending or not pending.owner or not self:is_mounted() or not self:_hover_allowed() then
                self:_clear_hover()
                return
            end
            self._elapsed = self._elapsed + dt
            local current = self.widget --[[@as Tooltip]]
            if self._elapsed >= current.show_delay then
                self:_show(pending)
            end
        end)
    end
    self._ticker:start()
end

---@param previous    Tooltip?
---@param defer_leave boolean?
function TooltipState:_clear_hover(previous, defer_leave)
    local widget = previous or self.widget --[[@as Tooltip]]
    local shown = self.hovered
    if self._ticker then
        self._ticker:stop()
    end
    if self._group then
        self._group.active[self] = nil
        if self._group.hover == self then
            self._group.hover = nil
        end
        self._group = nil
    end
    self.hovered = false
    self._pending = false
    self._pending_anchor = nil
    self._manual = false
    self.hover_label = ''
    self.hover_point = nil
    self:_remove_portal()
    if self._prepare_owner then
        self._prepare_owner:cancel_prepare(self._prepare_callback)
    end
    if shown then
        self:_mark_paint()
        local on_hover_leave = widget.on_hover_leave
        if on_hover_leave then
            local owner = defer_leave and self.context and self.context.owner or nil
            if owner then
                owner:after_finalize(on_hover_leave)
            else
                on_hover_leave()
            end
        end
    end
end

function TooltipState:_mark_paint()
    local render_object = self._portal and self._portal.content
    if not render_object and not self._overlay then
        render_object = self.context and self.context:first_render_object()
    end
    if render_object then
        render_object:mark_needs_paint()
    end
end

---@param context BuildContext
---@return boolean
function Tooltip.dismiss_all_tooltips(context)
    local owner = context.owner and context.owner.render_owner
    local group = owner and groups[owner]
    if not group then
        return false
    end
    local snapshot = {}
    for state in pairs(group.active) do
        snapshot[#snapshot + 1] = state
    end
    for _, state in ipairs(snapshot) do
        state._suppressed = state._pointer_inside
        state:_clear_hover()
    end
    return #snapshot > 0
end

---@return boolean
function TooltipState:ensure_tooltip_visible()
    local anchor = self.context and self.context:first_render_object()
    local owner = anchor and anchor.owner
    if not anchor or not owner or not self:_hover_allowed() or self:_label() == '' then
        return false
    end
    local group = group_for(owner)
    self._group = group
    group.active[self] = true
    if group.hover == self then
        group.hover = nil
    end
    self._suppressed = false
    self._manual = true
    self:_show(anchor)
    return true
end

function TooltipState:_invalidate_paint()
    self:_mark_paint()
    self:_schedule_text()
end

function TooltipState:_schedule_text()
    local widget = self.widget --[[@as Tooltip]]
    local label = self:_label()
    if not self.hovered or not self:_hover_allowed() or label == '' then
        if self._prepare_owner then
            self._prepare_owner:cancel_prepare(self._prepare_callback)
        end
        return
    end
    local bounds = self:_effective_bounds()
    if self._paragraph and self._paragraph_label == label
        and self._paragraph_style == widget.style and self._paragraph_bounds == bounds then
        if self._prepare_owner then
            self._prepare_owner:cancel_prepare(self._prepare_callback)
        end
        return
    end
    local owner = self.context and self.context.owner and self.context.owner.render_owner
    if owner then
        if self._prepare_owner and self._prepare_owner ~= owner then
            self._prepare_owner:cancel_prepare(self._prepare_callback)
        end
        self._prepare_owner = owner
        owner:schedule_prepare(self._prepare_callback)
    end
end

function TooltipState:_prepare_text()
    if not self:is_mounted() or not self.hovered or not self:_hover_allowed() then
        return
    end
    local widget = self.widget --[[@as Tooltip]]
    local label = self:_label()
    local measurer = self._text_layout or text_layout_mod.get_default()
    if label == '' or measurer == nil then
        if self._paragraph then
            self:_mark_paint()
        end
        self._paragraph = nil
        return
    end
    local bounds = self:_effective_bounds()
    local paragraph = measurer:layout(label, widget.style, bounds)
    local width = paragraph.size.width
    if widget.width_for_text then
        width = widget.width_for_text(measurer, label, widget.style)
    end
    if type(width) ~= 'number' or width < 0 or width ~= width or width == math.huge then
        raise(std.ValueError('Tooltip.width_for_text must return a finite non-negative width'))
    end
    self._paragraph = paragraph
    self._paragraph_label = label
    self._paragraph_style = widget.style
    self._paragraph_width = max(width, paragraph.size.width)
    self._paragraph_bounds = bounds
    self:_mark_paint()
end

---@param canvas Canvas
---@param offset Offset
---@param size   Size
function TooltipState:_paint_tooltip(canvas, offset, size)
    local widget = self.widget --[[@as Tooltip]]
    local label = self:_label()
    if self.hovered and self:_hover_allowed() and label ~= '' then
        if widget.paint_for_point and self.hover_point then
            widget.paint_for_point(canvas, offset, self.hover_point, label)
        end
        local paragraph = self._paragraph
        if paragraph == nil or self._paragraph_label ~= label or self._paragraph_style ~= widget.style then
            return
        end
        local visual_width = self._paragraph_width or paragraph.size.width
        local anchor_left, anchor_top, bounds_width, bounds_height = self:_resolve_frame()
        local available_width = bounds_width and max(0, bounds_width - widget.margin * 2) or visual_width
        local width = math.min(visual_width, available_width)
        local height = paragraph.size.height
        local anchor_width = widget.anchor_width or size.width
        local anchor_height = widget.anchor_height or size.height
        local center_x = anchor_left + anchor_width / 2
        local y = anchor_top - widget.gap + widget.offset_y
        ---@type AnchorName
        local anchor = anchor_mod.Anchor.BOTTOM_CENTER
        if widget.follow_pointer and self.hover_point then
            local point_x = self.hover_point.x
            if widget.position_for_point then
                point_x = widget.position_for_point(self.hover_point, label) or point_x
            end
            center_x = anchor_left + point_x
        end
        center_x = center_x + widget.offset_x
        if bounds_width then
            center_x = max(widget.margin + width / 2, math.min(center_x, bounds_width - widget.margin - width / 2))
        end
        if bounds_height then
            if y - height < widget.margin then
                y = anchor_top + anchor_height + widget.gap + widget.offset_y
                anchor = anchor_mod.Anchor.TOP_CENTER
            end
            if anchor == anchor_mod.Anchor.BOTTOM_CENTER then
                y = max(widget.margin + height, math.min(y, bounds_height - widget.margin))
            else
                y = max(widget.margin, math.min(y, bounds_height - widget.margin - height))
            end
        end
        local position = (offset + Offset(center_x - anchor_left, y - anchor_top)) --[[@as Offset]]
        canvas:save()
        local ok, err = pcall(function ()
            if paragraph.size.width > width then
                local clip_top = anchor == anchor_mod.Anchor.BOTTOM_CENTER and position.y - height or position.y
                canvas:clip_rect(Rect.from_ltwh(position.x - width / 2, clip_top, width, height))
            end
            canvas:draw_text(paragraph, position, text_paint_mod.TextPaint({ anchor = anchor }))
        end)
        canvas:restore()
        if not ok then
            error(err, 0)
        end
    end
end

---@return Widget?
function TooltipState:build()
    -- Every rebuild clears old inherited registrations; keep the service
    -- dependency subscribed even when only the parent Widget changed.
    self:did_change_dependencies()
    local widget = self.widget --[[@as Tooltip]]
    local overlay = overlay_mod.OverlayScope.maybe_of(assert(self.context))
    if self._overlay ~= overlay then
        self:_clear_hover()
        self._overlay = overlay
    end
    local children = {}
    if widget.child then
        children[1] = widget.child
    end
    if not overlay then
        children[#children + 1] = Positioned({
            left = 0,
            top = 0,
            right = 0,
            bottom = 0,
            child = CustomPaint({
                draw = function (canvas, offset, size)
                    self:_paint_tooltip(canvas, offset, size)
                end
            })
        })
    end
    return GestureDetector(Stack({ children = children }), {
        expand = widget.expand,
        paint_on_hover = not overlay,
        on_size_change = function ()
            if self.hovered then
                self:_mark_paint()
            end
        end,
        on_leave = function ()
            self._pointer_inside = false
            self._suppressed = false
            if not self._manual then
                self:_clear_hover()
            end
        end,
        on_hover_move = function (anchor, point)
            self._pointer_inside = true
            if not self:_hover_allowed() or self._suppressed or not anchor.owner then
                return
            end
            local label = widget.text_for_point and (widget.text_for_point(point) or '') or ''
            if label == '' and widget.text == '' and (widget.enabled or widget.disabled_text == '') then
                self:_clear_hover()
                return
            end
            if not self._manual then
                local group = group_for(anchor.owner)
                local generation = anchor.owner.hover_generation
                if group.generation == generation and group.hover ~= self then
                    return
                end
                if group.hover and group.hover ~= self then
                    group.hover:_clear_hover()
                end
                self._group = group
                group.hover, group.generation = self, generation
                group.active[self] = true
            end
            if not self.hovered and not self._pending then
                self:_start_hover(anchor)
            end
            if widget.follow_pointer or widget.text_for_point or widget.on_hover_point or widget.paint_for_point then
                local changed = self.hover_point == nil or self.hover_point.x ~= point.x
                    or self.hover_point.y ~= point.y or self.hover_label ~= label
                if changed then
                    self.hover_label = label
                    self.hover_point = point
                    if self.hovered and widget.on_hover_point then
                        widget.on_hover_point(point, widget.text_for_point and label or nil)
                    end
                    self:_invalidate_paint()
                end
            end
        end
    })
end

---@return TooltipState
function Tooltip:create_state()
    return TooltipState()
end

M.Tooltip = Tooltip

return M
