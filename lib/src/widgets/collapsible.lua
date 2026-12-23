-- Generic animated collapsible container with clipped height reveal, fade, and
-- subtle slide transition. Zero idle tickers when settled.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local transform_mod = require 'src.foundation.transform'
local constraints_mod = require 'src.layout.constraints'
local render_object_mod = require 'src.render.render_object'
local context_mod = require 'src.render.painting_context'
local curve_mod = require 'src.animation.curve'
local animation_mod = require 'src.animation.controller'
local framework_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local flex_mod = require 'src.widgets.flex'
local visibility_mod = require 'src.widgets.visibility'
local transform_box_mod = require 'src.widgets.transform_box'
local sized_box_mod = require 'src.widgets.sized_box'

local math = math
local type = type

local max = math.max
local min = math.min
local huge = math.huge
local raise = std.raise
local Offset = geometry.Offset
local Size = geometry.Size
local Rect = geometry.Rect
local Matrix2D = transform_mod.Matrix2D
local Constraints = constraints_mod.Constraints
local RenderObject = render_object_mod.RenderObject
local Curves = curve_mod.Curves
local AnimationController = animation_mod.AnimationController
local StatefulWidget = framework_mod.StatefulWidget
local SingleChildRenderObjectWidget = framework_mod.SingleChildRenderObjectWidget
local State = state_mod.State
local Column = flex_mod.Column
local Opacity = visibility_mod.Opacity
local Offstage = visibility_mod.Offstage
local TransformBox = transform_box_mod.TransformBox
local SizedBox = sized_box_mod.SizedBox

---@class mod.src.widgets.collapsible
local M = {}

---@param value any
---@param name  string
---@return number
local function non_negative(value, name)
    if type(value) ~= 'number' or value ~= value or value == huge or value == -huge or value < 0 then
        raise(std.ValueError('Collapsible.' .. name .. ' must be a finite non-negative number'))
    end
    return value
end

---@class RenderCollapsibleClip: RenderObject
---@field factor number
---@overload fun(factor: number?): self
local RenderCollapsibleClip = std.class.new('RenderCollapsibleClip', RenderObject)

---@param factor number?
function RenderCollapsibleClip:__init(factor)
    RenderObject.__init(self)
    local initial = factor or 1
    self.factor = max(0, min(1, initial))
end

---@param factor number
function RenderCollapsibleClip:set_factor(factor)
    local next_factor = max(0, min(1, factor))
    if self.factor == next_factor then
        return
    end
    self.factor = next_factor
    self:mark_needs_layout()
end

---@param constraints Constraints
function RenderCollapsibleClip:__perform_layout(constraints)
    local child = self._children[1]
    if child == nil then
        self.size = constraints:constrain_size(Size(0, 0))
        return
    end
    local child_constraints = Constraints(constraints.min_width, constraints.max_width, 0, constraints.max_height)
    child:layout(child_constraints, true)
    self.size = constraints:constrain_size(Size(child.size.width, child.size.height * self.factor))
    child.parent_data.offset = Offset.zero()
end

---@param canvas PaintingContext
---@param offset Offset
function RenderCollapsibleClip:__paint(canvas, offset)
    local child = self._children[1]
    if child == nil then
        return
    end
    local clip_bounds = self.factor < 0.999 and Rect.from_offset_size(offset, self.size) or nil
    if canvas:is_recording_layers() then
        canvas:paint_child(child, offset, function (target, paint)
            if clip_bounds == nil then
                paint()
                return
            end
            context_mod.with_canvas_save(target, function ()
                target:clip_rect(clip_bounds)
                paint()
            end)
        end)
        return
    end
    if clip_bounds == nil then
        canvas:paint_child(child, offset)
        return
    end
    canvas:with_save(function ()
        canvas:clip_rect(clip_bounds)
        canvas:paint_child(child, offset)
    end)
end

---@param position Offset
---@return RenderObject?
function RenderCollapsibleClip:hit_test(position)
    if not self:__hit_test_bounds(position) then
        return nil
    end
    local child = self._children[1]
    if child ~= nil then
        local offset = child.parent_data.offset or Offset.zero()
        local hit = child:hit_test(Offset(position.x - offset.x, position.y - offset.y))
        if hit ~= nil then
            return hit
        end
    end
    return self
end

---@param out           PointerRegion[]?
---@param local_to_root Matrix2D?
---@param ancestor_clip Rect?
---@return PointerRegion[]
function RenderCollapsibleClip:collect_pointer_regions(out, local_to_root, ancestor_clip)
    out = out or {}
    local_to_root = local_to_root or Matrix2D.identity()
    self:_append_pointer_region(out, local_to_root, ancestor_clip)
    local child = self._children[1]
    if child == nil then
        return out
    end
    local child_clip = self.factor < 0.999 and self:_pointer_child_clip(local_to_root, ancestor_clip) or ancestor_clip
    local offset = child.parent_data.offset or Offset.zero()
    local child_mapping = local_to_root:multiply(Matrix2D.translation(offset.x, offset.y))
    child:_collect_clipped_pointer_regions(out, child_mapping, child_clip)
    return out
end

---@class CollapsibleClip: SingleChildRenderObjectWidget
---@field factor number
---@overload fun(child: Widget, factor: number): self
local CollapsibleClip = std.class.new('CollapsibleClip', SingleChildRenderObjectWidget)

---@param child  Widget
---@param factor number
function CollapsibleClip:__init(child, factor)
    self.child = child
    self.factor = factor
end

---@return RenderCollapsibleClip
function CollapsibleClip:create_render_object()
    return RenderCollapsibleClip(self.factor)
end

---@param render_object RenderCollapsibleClip
function CollapsibleClip:update_render_object(render_object)
    render_object:set_factor(self.factor)
end

---@class _CollapsibleOptions
---@field expanded          boolean
---@field child?            Widget
---@field children?         Widget[]
---@field spacing?          number
---@field duration?         number
---@field estimated_height? number
---@field slide_distance?   number
---@field maintain_state?   boolean
---@field key?              any

---@class Collapsible: StatefulWidget
---@field expanded         boolean
---@field child            Widget?
---@field children         Widget[]?
---@field spacing          number
---@field duration         number
---@field estimated_height number?
---@field slide_distance   number
---@field maintain_state   boolean
---@overload fun(options: _CollapsibleOptions): self
local Collapsible = std.class.new('Collapsible', StatefulWidget)

---@param options _CollapsibleOptions
function Collapsible:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('Collapsible expects an options table'))
    end
    if type(options.expanded) ~= 'boolean' then
        raise(std.TypeError('Collapsible.expanded must be a boolean'))
    end
    self.key = options.key
    self.expanded = options.expanded
    self.child = options.child
    self.children = options.children
    self.spacing = non_negative(options.spacing == nil and 2 or options.spacing, 'spacing')
    self.duration = non_negative(options.duration == nil and 0.15 or options.duration, 'duration')
    self.estimated_height = options.estimated_height ~= nil
        and non_negative(options.estimated_height, 'estimated_height')
        or nil
    self.slide_distance = non_negative(options.slide_distance == nil and 10 or options.slide_distance, 'slide_distance')
    self.maintain_state = options.maintain_state == true
end

---@class CollapsibleState: State
---@field widget        Collapsible
---@field progress      number
---@field private _anim AnimationController?
---@overload fun(): self
local CollapsibleState = std.class.new('CollapsibleState', State)

function CollapsibleState:__init()
    std.super(CollapsibleState, self, State).__init(self)
    self.progress = 0
    self._anim = nil
end

function CollapsibleState:init_state()
    local widget = self.widget --[[@as Collapsible]]
    self.progress = widget.expanded and 1 or 0
end

---@param old_widget Collapsible
function CollapsibleState:did_update_widget(old_widget)
    local widget = self.widget --[[@as Collapsible]]
    if widget.expanded == old_widget.expanded then
        return
    end
    local scheduler = self.context and self.context.owner and self.context.owner.scheduler
    if scheduler == nil or widget.duration <= 0 then
        self.progress = widget.expanded and 1 or 0
        return
    end
    if self._anim == nil then
        local anim = AnimationController(scheduler, {
            duration = widget.duration,
            value = self.progress,
            curve = Curves.ease_out
        })
        anim:add_listener(function (controller)
            local owner = self.context and self.context.owner
            if self:is_mounted() and not (owner and owner._state_lock_depth > 0) then
                self:set_state(function ()
                    self.progress = controller.value
                end)
            end
        end)
        self._anim = anim
    else
        self._anim.duration = widget.duration
    end
    if widget.expanded then
        self._anim:forward()
    else
        self._anim:reverse()
    end
end

function CollapsibleState:dispose()
    if self._anim ~= nil then
        self._anim:dispose()
        self._anim = nil
    end
end

---@return Widget
function CollapsibleState:build()
    local widget = self.widget --[[@as Collapsible]]
    ---@type Widget
    local content
    if widget.child ~= nil then
        content = widget.child
    elseif widget.children ~= nil and #widget.children > 0 then
        content = Column({
            main_axis_size = 'min',
            cross_alignment = 'stretch',
            spacing = widget.spacing,
            children = widget.children
        })
    else
        return SizedBox.shrink()
    end

    if self.progress <= 0.01 and not widget.expanded then
        if widget.maintain_state then
            return Offstage({ offstage = true, child = content })
        end
        return SizedBox.shrink()
    end
    if self.progress >= 0.999 and widget.expanded then
        return content --[[@as Widget]]
    end

    local p = max(0, min(1, self.progress))
    return CollapsibleClip(Opacity({
            opacity = p,
            child = TransformBox(content, {
                translation = Offset(0, -(1 - p) * widget.slide_distance)
            })
        }), p)
end

---@return CollapsibleState
function Collapsible:create_state()
    return CollapsibleState()
end

M.Collapsible = Collapsible
M.CollapsibleState = CollapsibleState

return M
