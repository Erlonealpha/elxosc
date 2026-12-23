-- Configurable anchored overlay popover primitive. Supports hover, click and
-- manual triggers, open/close delays with hover bridging, viewport flip/clamp,
-- mutual-exclusion groups, press+release-outside barrier dismiss, ESC dismiss
-- and zero-idle frame-clock enter/exit transitions.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local curve_mod = require 'src.animation.curve'
local animation_mod = require 'src.animation.controller'
local anchored_render_mod = require 'src.render.anchored_position'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local overlay_mod = require 'src.widgets.overlay'
local navigation_mod = require 'src.widgets.navigation'
local gesture_mod = require 'src.widgets.gesture_detector'
local stack_mod = require 'src.widgets.stack'
local visibility_mod = require 'src.widgets.visibility'
local offset_box_mod = require 'src.widgets.offset_box'
local transform_box_mod = require 'src.widgets.transform_box'
local sized_box_mod = require 'src.widgets.sized_box'

local ipairs = ipairs
local math = math
local pairs = pairs
local setmetatable = setmetatable
local type = type

local huge = math.huge
local raise = std.raise
local Color = color_mod.Color
local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local Curves = curve_mod.Curves
local AnimationController = animation_mod.AnimationController
local RenderAnchoredPosition = anchored_render_mod.RenderAnchoredPosition
local Widget = widget_mod.Widget
local SingleChildRenderObjectWidget = widget_mod.SingleChildRenderObjectWidget
local StatefulWidget = widget_mod.StatefulWidget
local State = state_mod.State
local OverlayEntry = overlay_mod.OverlayEntry
local OverlayScope = overlay_mod.OverlayScope
local ModalBarrier = navigation_mod.ModalBarrier
local GestureDetector = gesture_mod.GestureDetector
local Stack = stack_mod.Stack
local Opacity = visibility_mod.Opacity
local OffsetBox = offset_box_mod.OffsetBox
local LayoutScaleBox = transform_box_mod.LayoutScaleBox
local SizedBox = sized_box_mod.SizedBox

---@class mod.src.widgets.popover
local M = {}

---@alias PopoverTrigger
--- | 'click'
--- | 'hover'
--- | 'manual'
--- | 'hover_and_click'

local VALID_TRIGGERS = { click = true, hover = true, manual = true, hover_and_click = true }
local VALID_DIRECTIONS = { top = true, bottom = true, left = true, right = true }
local VALID_ALIGNMENTS = { start = true, center = true, ['end'] = true }

---@type table<OverlayState, table<string, PopoverState>>
local ACTIVE_GROUPS = setmetatable({}, { __mode = 'k' })

---@param value number
---@return boolean
local function is_finite(value)
    return type(value) == 'number' and value == value and value ~= huge and value ~= -huge
end

---@param value any
---@param name  string
---@return number
local function non_negative(value, name)
    if not is_finite(value) or value < 0 then
        raise(std.ValueError('Popover.' .. name .. ' must be a finite non-negative number'))
    end
    return value
end

---@param direction PopoverDirection
---@param distance  number
---@param progress  number
---@return Offset
local function slide_offset_for(direction, distance, progress)
    if distance == 0 or progress >= 1 then
        return Offset.zero()
    end
    local delta = distance * (1 - progress)
    if direction == 'top' then
        return Offset(0, delta)
    elseif direction == 'bottom' then
        return Offset(0, -delta)
    elseif direction == 'left' then
        return Offset(delta, 0)
    end
    return Offset(-delta, 0)
end

-- == AnchoredPosition =======================================================

---@class _AnchoredPositionOptions
---@field anchor_rect            Rect
---@field direction?             PopoverDirection
---@field alignment?             PopoverAlignment
---@field gap?                   number
---@field margin?                number
---@field flip?                  boolean
---@field clamp?                 boolean
---@field on_resolved_direction? fun(direction: PopoverDirection)
---@field child?                 Widget
---@field key?                   any

---@class AnchoredPosition: SingleChildRenderObjectWidget
---@field anchor_rect           Rect
---@field direction             PopoverDirection
---@field alignment             PopoverAlignment
---@field gap                   number
---@field margin                number
---@field flip                  boolean
---@field clamp                 boolean
---@field on_resolved_direction (fun(direction: PopoverDirection))?
---@overload fun(options: _AnchoredPositionOptions): self
local AnchoredPosition = std.class.new('AnchoredPosition', SingleChildRenderObjectWidget)

---@param options _AnchoredPositionOptions
function AnchoredPosition:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('AnchoredPosition expects an options table'))
    end
    self.key = options.key
    self.child = options.child
    self.anchor_rect = options.anchor_rect
    self.direction = options.direction or 'bottom'
    self.alignment = options.alignment or 'center'
    self.gap = options.gap == nil and 6 or options.gap
    self.margin = options.margin == nil and 8 or options.margin
    self.flip = options.flip ~= false
    self.clamp = options.clamp ~= false
    self.on_resolved_direction = options.on_resolved_direction
end

---@return RenderAnchoredPosition
function AnchoredPosition:create_render_object()
    return RenderAnchoredPosition(nil, {
        anchor_rect = self.anchor_rect,
        direction = self.direction,
        alignment = self.alignment,
        gap = self.gap,
        margin = self.margin,
        flip = self.flip,
        clamp = self.clamp,
        on_resolved_direction = self.on_resolved_direction
    })
end

---@param render_object RenderAnchoredPosition
function AnchoredPosition:update_render_object(render_object)
    render_object:update_options({
        anchor_rect = self.anchor_rect,
        direction = self.direction,
        alignment = self.alignment,
        gap = self.gap,
        margin = self.margin,
        flip = self.flip,
        clamp = self.clamp,
        on_resolved_direction = self.on_resolved_direction
    })
end

-- == PopoverController ======================================================

---@alias PopoverListener fun(open: boolean)

---@class PopoverController: std.object
---@field private _open      boolean
---@field private _listeners table<PopoverListener, true>
---@field _mutation_gen      integer
---@overload fun(initial_open?: boolean): self
local PopoverController = std.class.new('PopoverController')

---@param initial_open boolean?
function PopoverController:__init(initial_open)
    if initial_open ~= nil and type(initial_open) ~= 'boolean' then
        raise(std.TypeError('PopoverController.initial_open must be a boolean'))
    end
    self._open = initial_open == true
    self._listeners = {}
    self._mutation_gen = 0
end

---@return boolean
function PopoverController:is_open()
    return self._open
end

---@param callback PopoverListener
---@return fun(): boolean
function PopoverController:add_listener(callback)
    if type(callback) ~= 'function' then
        raise(std.TypeError('PopoverController listener must be a function'))
    end
    self._listeners[callback] = true
    local active = true
    return function ()
        if not active then
            return false
        end
        active = false
        self._listeners[callback] = nil
        return true
    end
end

---@param open boolean
---@return boolean
function PopoverController:set_open(open)
    if type(open) ~= 'boolean' then
        raise(std.TypeError('PopoverController:set_open expects a boolean'))
    end
    if self._open == open then
        return false
    end
    self._open = open
    self._mutation_gen = self._mutation_gen + 1
    local snapshot = {}
    for listener in pairs(self._listeners) do
        snapshot[#snapshot + 1] = listener
    end
    for _, listener in ipairs(snapshot) do
        listener(open)
    end
    return true
end

---@return boolean
function PopoverController:open()
    return self:set_open(true)
end

---@return boolean
function PopoverController:close()
    return self:set_open(false)
end

---@return boolean
function PopoverController:toggle()
    return self:set_open(not self._open)
end

-- == Popover ================================================================

---@class _PopoverOptions
---@field child                Widget
---@field content?             Widget
---@field content_builder?     fun(context: BuildContext, controller: PopoverController): Widget?
---@field controller?          PopoverController
---@field trigger?             PopoverTrigger
---@field open_delay?          number
---@field close_delay?         number
---@field preferred_direction? PopoverDirection
---@field alignment?           PopoverAlignment
---@field gap?                 number
---@field margin?              number
---@field flip?                boolean
---@field clamp?               boolean
---@field inherit_scale?       boolean
---@field barrier_dismissible? boolean
---@field barrier_color?       Color?
---@field dismiss_on_escape?   boolean
---@field group?               string?
---@field animation_duration?  number
---@field slide_offset?        number
---@field enabled?             boolean
---@field on_open_changed?     fun(open: boolean)
---@field key?                 any

---@class Popover: StatefulWidget
---@field child               Widget
---@field content             Widget?
---@field content_builder     (fun(context: BuildContext, controller: PopoverController): Widget?)?
---@field controller          PopoverController?
---@field trigger             PopoverTrigger
---@field open_delay          number
---@field close_delay         number
---@field preferred_direction PopoverDirection
---@field alignment           PopoverAlignment
---@field gap                 number
---@field margin              number
---@field flip                boolean
---@field clamp               boolean
---@field inherit_scale       boolean
---@field barrier_dismissible boolean
---@field barrier_color       Color?
---@field dismiss_on_escape   boolean
---@field group               string?
---@field animation_duration  number
---@field slide_offset        number
---@field enabled             boolean
---@field on_open_changed     (fun(open: boolean))?
---@overload fun(options: _PopoverOptions): self
local Popover = std.class.new('Popover', StatefulWidget)

---@param options _PopoverOptions
function Popover:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Popover expects an options table'))
    end
    if not std.isinstance(options.child, Widget) then
        raise(std.TypeError('Popover.child must be a Widget'))
    end
    if options.content ~= nil and not std.isinstance(options.content, Widget) then
        raise(std.TypeError('Popover.content must be a Widget or nil'))
    end
    if options.content_builder ~= nil and type(options.content_builder) ~= 'function' then
        raise(std.TypeError('Popover.content_builder must be a function or nil'))
    end
    if options.controller ~= nil and not std.isinstance(options.controller, PopoverController) then
        raise(std.TypeError('Popover.controller must be a PopoverController or nil'))
    end
    local trigger = options.trigger or 'click'
    if type(trigger) ~= 'string' or not VALID_TRIGGERS[trigger] then
        raise(std.ValueError('Popover.trigger must be click, hover, manual or hover_and_click'))
    end
    local direction = options.preferred_direction or 'bottom'
    if type(direction) ~= 'string' or not VALID_DIRECTIONS[direction] then
        raise(std.ValueError('Popover.preferred_direction must be top, bottom, left or right'))
    end
    local alignment = options.alignment or 'center'
    if type(alignment) ~= 'string' or not VALID_ALIGNMENTS[alignment] then
        raise(std.ValueError('Popover.alignment must be start, center or end'))
    end
    if options.barrier_color ~= nil and not dataclass.isinstance(options.barrier_color, Color) then
        raise(std.TypeError('Popover.barrier_color must be a Color or nil'))
    end
    if options.group ~= nil and (type(options.group) ~= 'string' or options.group == '') then
        raise(std.TypeError('Popover.group must be a non-empty string or nil'))
    end
    if options.on_open_changed ~= nil and type(options.on_open_changed) ~= 'function' then
        raise(std.TypeError('Popover.on_open_changed must be a function or nil'))
    end

    local uses_hover = trigger == 'hover' or trigger == 'hover_and_click'
    local default_close_delay = uses_hover and 0.18 or 0
    local default_barrier = trigger == 'click'

    self.key = options.key
    self.child = options.child
    self.content = options.content
    self.content_builder = options.content_builder
    self.controller = options.controller
    self.trigger = trigger --[[@as PopoverTrigger]]
    self.open_delay = non_negative(options.open_delay == nil and 0 or options.open_delay, 'open_delay')
    self.close_delay = non_negative(
        options.close_delay == nil and default_close_delay or options.close_delay, 'close_delay'
    )
    self.preferred_direction = direction --[[@as PopoverDirection]]
    self.alignment = alignment --[[@as PopoverAlignment]]
    self.gap = non_negative(options.gap == nil and 6 or options.gap, 'gap')
    self.margin = non_negative(options.margin == nil and 8 or options.margin, 'margin')
    self.flip = options.flip ~= false
    self.clamp = options.clamp ~= false
    self.inherit_scale = options.inherit_scale ~= false
    self.barrier_dismissible = options.barrier_dismissible == nil and default_barrier
        or options.barrier_dismissible == true
    self.barrier_color = options.barrier_color
    self.dismiss_on_escape = options.dismiss_on_escape ~= false
    self.group = options.group
    self.animation_duration = non_negative(
        options.animation_duration == nil and 0.14 or options.animation_duration, 'animation_duration'
    )
    self.slide_offset = non_negative(options.slide_offset == nil and 6 or options.slide_offset, 'slide_offset')
    self.enabled = options.enabled ~= false
    self.on_open_changed = options.on_open_changed
end

---@return Widget[]
function Popover:child_widgets()
    return { self.child }
end

---@class PopoverState: State
---@field widget                         Popover
---@field private _controller            PopoverController
---@field private _unsub                 (fun(): boolean)?
---@field private _overlay               OverlayState?
---@field private _entry                 OverlayEntry?
---@field private _is_open               boolean
---@field private _reported_open         boolean
---@field private _anchor_hovered        boolean
---@field private _popup_hovered         boolean
---@field private _pending_action        ('open' | 'close')?
---@field private _pending_elapsed       number
---@field private _pending_target        number
---@field private _delay_ticker          Ticker?
---@field private _anim                  AnimationController?
---@field private _anim_listener         (fun(controller: AnimationController))?
---@field private _anim_progress         number
---@field private _resolved_dir          PopoverDirection
---@field private _cached_rect           Rect
---@field private _cached_scale          Size
---@field private _content_version       integer
---@field private _built_content_version integer
---@field private _render_owner          RenderOwner?
---@field private _unsub_down            (fun(): boolean)?
---@field private _unsub_up              (fun(): boolean)?
---@field private _anchor_pointer_down   boolean
---@field private _anchor_down_gen       integer
---@overload fun(): self
local PopoverState = std.class.new('PopoverState', State)

function PopoverState:__init()
    std.super(PopoverState, self, State).__init(self)
    self._controller = nil
    self._unsub = nil
    self._overlay = nil
    self._entry = nil
    self._is_open = false
    self._reported_open = false
    self._anchor_hovered = false
    self._popup_hovered = false
    self._pending_action = nil
    self._pending_elapsed = 0
    self._pending_target = 0
    self._delay_ticker = nil
    self._anim = nil
    self._anim_listener = nil
    self._anim_progress = 0
    self._resolved_dir = 'bottom'
    self._cached_rect = Rect.from_ltwh(0, 0, 0, 0)
    self._cached_scale = Size(1, 1)
    self._content_version = 0
    self._built_content_version = -1
    self._render_owner = nil
    self._unsub_down = nil
    self._unsub_up = nil
    self._anchor_pointer_down = false
    self._anchor_down_gen = 0
end

---@param path   { node: RenderObject, point: Offset } []
---@param target RenderObject?
---@return boolean
local function path_contains_node(path, target)
    if target == nil or path == nil then
        return false
    end
    for _, entry in ipairs(path) do
        if entry.node == target then
            return true
        end
    end
    return false
end

function PopoverState:_unbind_click_listeners()
    if self._unsub_down then
        self._unsub_down()
        self._unsub_down = nil
    end
    if self._unsub_up then
        self._unsub_up()
        self._unsub_up = nil
    end
    self._render_owner = nil
    self._anchor_pointer_down = false
end

---@param render_owner RenderOwner?
---@param enabled      boolean
function PopoverState:_sync_click_listeners(render_owner, enabled)
    if not enabled or render_owner == nil then
        self:_unbind_click_listeners()
        return
    end
    if self._render_owner == render_owner and self._unsub_down ~= nil and self._unsub_up ~= nil then
        return
    end
    self:_unbind_click_listeners()
    if type(render_owner.add_pointer_down_listener) ~= 'function'
        or type(render_owner.add_pointer_up_listener) ~= 'function' then
        return
    end
    self._render_owner = render_owner
    self._unsub_down = render_owner:add_pointer_down_listener(function (path, pointer)
        local button = pointer and pointer.button
        if button ~= nil and button ~= 'left' then
            return
        end
        local anchor = self.context and self.context:first_render_object()
        if path_contains_node(path, anchor) then
            self._anchor_pointer_down = true
            self._anchor_down_gen = self._controller and self._controller._mutation_gen or 0
        else
            self._anchor_pointer_down = false
        end
    end)
    self._unsub_up = render_owner:add_pointer_up_listener(function (path, pointer)
        if not self._anchor_pointer_down then
            return
        end
        local button = pointer and pointer.button
        if button ~= nil and button ~= 'left' then
            return
        end
        self._anchor_pointer_down = false
        if not self:is_mounted() then
            return
        end
        local widget = self.widget --[[@as Popover]]
        if widget == nil or not widget.enabled then
            return
        end
        local anchor = self.context and self.context:first_render_object()
        if not path_contains_node(path, anchor) then
            return
        end
        if self._controller ~= nil and self._controller._mutation_gen == self._anchor_down_gen then
            self:_cancel_delay()
            self._controller:toggle()
        end
    end)
end

---@param controller PopoverController
function PopoverState:_bind_controller(controller)
    if self._controller == controller then
        return
    end
    if self._unsub then
        self._unsub()
        self._unsub = nil
    end
    self._controller = controller
    self._unsub = controller:add_listener(function (open)
        self:_cancel_delay()
        if open then
            self:_open_now()
        else
            self:_close_now(false)
        end
    end)
end

function PopoverState:init_state()
    local widget = self.widget --[[@as Popover]]
    self._resolved_dir = widget.preferred_direction
    self:_bind_controller(widget.controller or PopoverController(false))
end

---@param old_widget Popover
function PopoverState:did_update_widget(old_widget)
    local widget = self.widget --[[@as Popover]]
    if widget.controller ~= old_widget.controller then
        self:_bind_controller(widget.controller or PopoverController(self._is_open))
    end
    if old_widget.group ~= widget.group and self._is_open then
        self:_unregister_group(old_widget.group)
        self:_register_group(widget.group)
    end
    if not widget.enabled and self._is_open then
        self:_cancel_delay()
        self._controller:close()
        self:_close_now(true)
        return
    end
    if self._entry then
        local overlay_changed = old_widget.content ~= widget.content or old_widget.content_builder
            ~= widget.content_builder
            or old_widget.preferred_direction ~= widget.preferred_direction or old_widget.alignment ~= widget.alignment
            or old_widget.gap ~= widget.gap or old_widget.margin ~= widget.margin
            or old_widget.flip ~= widget.flip or old_widget.clamp ~= widget.clamp
            or old_widget.inherit_scale ~= widget.inherit_scale or old_widget.barrier_dismissible
                ~= widget.barrier_dismissible
            or old_widget.barrier_color ~= widget.barrier_color or old_widget.slide_offset ~= widget.slide_offset
            or old_widget.trigger ~= widget.trigger or old_widget.close_delay ~= widget.close_delay
        if overlay_changed then
            self._content_version = self._content_version + 1
            local owner = self.context and self.context.owner
            if owner and (owner._building or owner._state_lock_depth > 0) then
                owner:after_finalize(function ()
                    if self:is_mounted() and self._entry and self._built_content_version ~= self._content_version then
                        self._entry:mark_needs_build()
                    end
                end)
            else
                self._entry:mark_needs_build()
            end
        end
    end
end

function PopoverState:_cancel_delay()
    self._pending_action = nil
    self._pending_elapsed = 0
    self._pending_target = 0
    if self._delay_ticker then
        self._delay_ticker:stop()
    end
end

---@param action 'open' | 'close'
---@param delay  number
function PopoverState:_schedule_delay(action, delay)
    self:_cancel_delay()
    if delay <= 0 then
        if action == 'open' then
            self._controller:open()
            self:_open_now()
        else
            self._controller:close()
            self:_close_now(false)
        end
        return
    end
    local scheduler = self.context and self.context.owner and self.context.owner.scheduler
    if not scheduler then
        if action == 'open' then
            self._controller:open()
            self:_open_now()
        else
            self._controller:close()
            self:_close_now(false)
        end
        return
    end
    self._pending_action = action
    self._pending_elapsed = 0
    self._pending_target = delay
    if not self._delay_ticker then
        self._delay_ticker = self:create_ticker(function (dt)
            if not self:is_mounted() or self._pending_action == nil then
                self:_cancel_delay()
                return
            end
            self._pending_elapsed = self._pending_elapsed + dt
            if self._pending_elapsed >= self._pending_target then
                local next_action = self._pending_action
                self:_cancel_delay()
                if next_action == 'open' then
                    self._controller:open()
                    self:_open_now()
                else
                    self._controller:close()
                    self:_close_now(false)
                end
            end
        end)
    end
    self._delay_ticker:start()
end

---@param open boolean
function PopoverState:_notify_open_changed(open)
    if self._reported_open == open then
        return
    end
    self._reported_open = open
    local widget = self.widget --[[@as Popover]]
    if widget and widget.on_open_changed then
        widget.on_open_changed(open)
    end
end

---@param group string?
function PopoverState:_register_group(group)
    if not group or not self._overlay then
        return
    end
    local bucket = ACTIVE_GROUPS[self._overlay]
    if not bucket then
        bucket = {}
        ACTIVE_GROUPS[self._overlay] = bucket
    end
    local previous = bucket[group]
    if previous and previous ~= self then
        previous._controller:close()
        previous:_close_now(true)
    end
    bucket[group] = self
end

---@param group string?
function PopoverState:_unregister_group(group)
    if not group or not self._overlay then
        return
    end
    local bucket = ACTIVE_GROUPS[self._overlay]
    if bucket and bucket[group] == self then
        bucket[group] = nil
    end
end

---@return Rect, Size
function PopoverState:_resolve_anchor_metrics()
    local overlay = self._overlay
    local context = self.context
    local anchor_ro = context and context:first_render_object()
    local overlay_ro = overlay and overlay.context and overlay.context:first_render_object()
    if anchor_ro and overlay_ro then
        local transform = anchor_ro:paint_transform_to(overlay_ro)
        if transform and transform.a > 0 and transform.d > 0 then
            local rect = Rect.from_ltwh(
                transform.tx, transform.ty, anchor_ro.size.width * transform.a, anchor_ro.size.height * transform.d
            )
            local scale = Size(transform.a, transform.d)
            self._cached_rect = rect
            self._cached_scale = scale
            return rect, scale
        end
    end
    return self._cached_rect, self._cached_scale
end

---@param entry OverlayEntry
function PopoverState:_remove_entry_safely(entry)
    local owner = self.context and self.context.owner
    if owner and (owner._state_lock_depth > 0 or owner._building) then
        owner:after_finalize(function ()
            entry:remove()
        end)
    else
        entry:remove()
    end
end

function PopoverState:_detach_entry()
    local entry = self._entry
    if entry then
        self._entry = nil
        self:_remove_entry_safely(entry)
    end
end

function PopoverState:_ensure_animation()
    local widget = self.widget --[[@as Popover]]
    if widget.animation_duration <= 0 then
        return nil
    end
    local scheduler = self.context and self.context.owner and self.context.owner.scheduler
    if not scheduler then
        return nil
    end
    if not self._anim then
        local anim = AnimationController(scheduler, {
            duration = widget.animation_duration,
            value = 0,
            curve = Curves.ease_out
        })
        self._anim_listener = function (controller)
            self._anim_progress = controller.value
            if not self._is_open and controller.status == 'dismissed' then
                self:_detach_entry()
                return
            end
            if self._entry then
                self._entry:mark_needs_build()
            end
        end
        anim:add_listener(self._anim_listener)
        self._anim = anim
    else
        self._anim.duration = widget.animation_duration
    end
    return self._anim
end

---@param overlay_context BuildContext
---@return Widget?
function PopoverState:_build_overlay_content(overlay_context)
    self._built_content_version = self._content_version
    local widget = self.widget --[[@as Popover]]
    local content
    if widget.content_builder then
        content = widget.content_builder(overlay_context, self._controller)
    else
        content = widget.content
    end
    if content == nil then
        return SizedBox.shrink()
    end

    local anchor_rect, scale = self:_resolve_anchor_metrics()
    local scale_x = widget.inherit_scale and scale.width or 1
    local scale_y = widget.inherit_scale and scale.height or 1
    local uses_hover = widget.trigger == 'hover' or widget.trigger == 'hover_and_click'

    local popup_handlers = {
        on_down = function ()
        end,
        on_up = function ()
        end
    }
    if uses_hover then
        popup_handlers.on_enter = function ()
            self._popup_hovered = true
            if self._pending_action == 'close' then
                self:_cancel_delay()
            end
        end
        popup_handlers.on_leave = function ()
            self._popup_hovered = false
            if self._is_open and not self._anchor_hovered then
                self:_schedule_delay('close', widget.close_delay)
            end
        end
    end
    local wrapped = GestureDetector(content, popup_handlers)

    if widget.inherit_scale and (scale_x ~= 1 or scale_y ~= 1) then
        wrapped = LayoutScaleBox(wrapped, {
            scale = Size(scale_x, scale_y),
            alignment = Offset.zero(),
            clip = false
        })
    end

    local progress = self._anim and self._anim_progress or 1
    local slide_scale = (self._resolved_dir == 'left' or self._resolved_dir == 'right') and scale_x or scale_y
    local slide = slide_offset_for(self._resolved_dir, widget.slide_offset * slide_scale, progress)
    wrapped = Opacity({
        opacity = progress,
        child = OffsetBox({
            offset = slide,
            child = wrapped
        })
    })

    local axis_scale = (widget.preferred_direction == 'left' or widget.preferred_direction == 'right') and scale_x
        or scale_y
    local positioned = AnchoredPosition({
        anchor_rect = anchor_rect,
        direction = widget.preferred_direction,
        alignment = widget.alignment,
        gap = widget.gap * axis_scale,
        margin = widget.margin,
        flip = widget.flip,
        clamp = widget.clamp,
        on_resolved_direction = function (dir)
            self._resolved_dir = dir
        end,
        child = wrapped
    })

    if widget.barrier_dismissible then
        return Stack({
            children = {
                ModalBarrier({
                    color = widget.barrier_color,
                    dismissible = true,
                    on_dismiss = function ()
                        self._controller:close()
                        self:_close_now(false)
                    end
                }),
                positioned
            }
        })
    end
    return positioned
end

function PopoverState:_open_now()
    local widget = self.widget --[[@as Popover]]
    if not self:is_mounted() or not widget.enabled then
        self._controller:close()
        return
    end
    local overlay = self._overlay
    if not overlay then
        self._controller:close()
        return
    end
    self:_cancel_delay()
    self._is_open = true
    self:_register_group(widget.group)
    self:_resolve_anchor_metrics()

    if not self._entry then
        local entry = OverlayEntry({
            key = self,
            builder = function (overlay_context)
                return self:_build_overlay_content(overlay_context)
            end
        })
        self._entry = entry
        overlay:insert(entry)
    else
        self._entry:mark_needs_build()
    end

    local anim = self:_ensure_animation()
    if anim then
        self._anim_progress = anim.value
        anim:forward()
    else
        self._anim_progress = 1
        if self._entry then
            self._entry:mark_needs_build()
        end
    end
    self:_notify_open_changed(true)
end

---@param immediate boolean
function PopoverState:_close_now(immediate)
    self:_cancel_delay()
    local was_open = self._is_open
    self._is_open = false
    self._popup_hovered = false
    local widget = self.widget --[[@as Popover]]
    if widget then
        self:_unregister_group(widget.group)
    end
    if was_open then
        self:_notify_open_changed(false)
    end
    if not self._entry then
        return
    end
    local anim = self._anim
    if not immediate and anim and self:is_mounted() and widget and widget.animation_duration > 0 then
        anim:reverse()
        if anim.status == 'dismissed' then
            self:_detach_entry()
        end
    else
        if anim then
            anim:stop()
            anim.value = 0
        end
        self._anim_progress = 0
        self:_detach_entry()
    end
end

---@param event KeyEvent?
---@return boolean
function PopoverState:can_handle_key(event)
    local widget = self.widget --[[@as Popover]]
    if not self._is_open or not widget or not widget.dismiss_on_escape then
        return false
    end
    return event == nil or event.key == 'ESC'
end

---@param event KeyEvent
---@return boolean
function PopoverState:handle_key(event)
    if not self:can_handle_key(event) then
        return false
    end
    self._controller:close()
    self:_close_now(false)
    return true
end

function PopoverState:dispose()
    self:_cancel_delay()
    self:_unbind_click_listeners()
    if self._unsub then
        self._unsub()
        self._unsub = nil
    end
    if self._anim then
        if self._anim_listener then
            self._anim:remove_listener(self._anim_listener)
            self._anim_listener = nil
        end
        self._anim:dispose()
        self._anim = nil
    end
    if self._delay_ticker then
        self._delay_ticker:stop()
        self._delay_ticker = nil
    end
    local widget = self.widget --[[@as Popover]]
    if widget then
        self:_unregister_group(widget.group)
    end
    self._is_open = false
    self._anchor_hovered = false
    self._popup_hovered = false
    self:_notify_open_changed(false)
    self:_detach_entry()
end

---@param context BuildContext
---@return Widget
function PopoverState:build(context)
    local widget = self.widget --[[@as Popover]]
    self._overlay = OverlayScope.maybe_of(context)

    if self._controller:is_open() and not self._is_open and widget.enabled and self._overlay then
        local owner = context.owner
        if owner and (owner._state_lock_depth > 0 or owner._building) then
            owner:after_finalize(function ()
                if self:is_mounted() and self._controller:is_open() and not self._is_open then
                    self:_open_now()
                end
            end)
        else
            self:_open_now()
        end
    end

    local trigger = widget.trigger
    local render_owner = context and context.owner and context.owner.render_owner
    local wants_click = widget.enabled and (trigger == 'click' or trigger == 'hover_and_click')
    self:_sync_click_listeners(render_owner, wants_click)
    if not widget.enabled or trigger == 'manual' then
        return widget.child
    end

    local handlers = {}
    if trigger == 'hover' or trigger == 'hover_and_click' then
        handlers.on_enter = function ()
            self._anchor_hovered = true
            if self._pending_action == 'close' then
                self:_cancel_delay()
            end
            if not self._is_open then
                self:_schedule_delay('open', widget.open_delay)
            end
        end
        handlers.on_leave = function ()
            self._anchor_hovered = false
            if self._pending_action == 'open' then
                self:_cancel_delay()
            end
            if self._is_open and not self._popup_hovered then
                self:_schedule_delay('close', widget.close_delay)
            end
        end
    end
    if trigger == 'click' or trigger == 'hover_and_click' then
        handlers.on_click = function ()
            self:_cancel_delay()
            self._controller:toggle()
        end
    end
    return GestureDetector(widget.child, handlers)
end

---@return PopoverState
function Popover:create_state()
    return PopoverState()
end

M.AnchoredPosition = AnchoredPosition
M.PopoverController = PopoverController
M.Popover = Popover
M.PopoverState = PopoverState

return M
