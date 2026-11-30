-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- A single-owner logical Overlay runtime.
--
-- OverlayEntry descriptors are mounted exactly once in the Overlay tree.  The
-- builder is invoked by a mounted Entry element, so returned State/Element
-- lifecycles are real framework lifecycles rather than a side table.  An
-- occluded or hidden entry may remain mounted behind RenderOffstage when
-- maintain_state is true; otherwise it is removed from the child list and
-- unmounted on the next build flush.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local builder_mod = require 'src.widgets.builder'
local state_mod = require 'src.widgets.state'
local stack_mod = require 'src.widgets.stack'
local offstage_mod = require 'src.widgets.visibility'
local render_stack_mod = require 'src.render.stack'
local render_object_mod = require 'src.render.render_object'
local context_mod = require 'src.render.painting_context'
local geometry = require 'src.foundation.geometry'

local ipairs = ipairs
local table = table
local type = type

local StatefulWidget = widget_mod.StatefulWidget
local InheritedWidget = widget_mod.InheritedWidget
local StatelessWidget = widget_mod.StatelessWidget
local State = state_mod.State
local Stack = stack_mod.Stack
local Offstage = offstage_mod.Offstage
local RenderStack = render_stack_mod.RenderStack
local RenderObject = render_object_mod.RenderObject
local Offset = geometry.Offset
local Rect = geometry.Rect

local raise = std.raise

---@class mod.src.widgets.overlay
local M = {}

---@generic T
---@param values T[]?
---@return T[]
local function copy_array(values)
    local out = {}
    for index, value in ipairs(values or {}) do
        out[index] = value
    end
    return out
end

-- == entries ================================================================

---@class _OverlayEntryOptions
---@field builder        ContextBuilder
---@field opaque         boolean?
---@field maintain_state boolean?
---@field visible        boolean?
---@field key            any?
---@field on_dispose     fun(entry: OverlayEntry)? internal lifecycle hook

---@class OverlayEntry: std.object
---@field builder             ContextBuilder
---@field opaque              boolean
---@field maintain_state      boolean
---@field visible             boolean
---@field key                 any
---@field private _overlay    OverlayState?
---@field private _mounted    boolean
---@field private _disposed   boolean
---@field private _finalized  boolean
---@field private _on_dispose fun(entry: OverlayEntry)?
---@overload fun(options: _OverlayEntryOptions): self
local OverlayEntry = std.class.new('OverlayEntry')

---@param options _OverlayEntryOptions
function OverlayEntry:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('OverlayEntry expects an options table'))
    end
    builder_mod.validate_callback(options.builder, 'OverlayEntry.builder')
    self.builder = options.builder
    self.opaque = options.opaque == true
    self.maintain_state = options.maintain_state ~= false
    self.visible = options.visible ~= false
    self.key = options.key or self
    self._on_dispose = options.on_dispose
    if self._on_dispose ~= nil and type(self._on_dispose) ~= 'function' then
        raise(std.TypeError('OverlayEntry.on_dispose must be a function'))
    end
    self._overlay = nil
    self._mounted = false
    self._disposed = false
    self._finalized = false
end

---@return boolean
function OverlayEntry:is_mounted()
    return self._mounted
end

---@return boolean
function OverlayEntry:is_attached()
    return self._overlay ~= nil
end

---@param state OverlayState
---@return boolean
function OverlayEntry:is_attached_to(state)
    return self._overlay == state
end

function OverlayEntry:_mark_removed()
    self._disposed = true
end

---@return boolean
function OverlayEntry:_finalize()
    if self._finalized then
        return false
    end
    self._finalized = true
    local callback = self._on_dispose
    self._on_dispose = nil
    if callback then
        callback(self)
    end
    return true
end

---@return boolean
function OverlayEntry:is_removed()
    return self._overlay == nil and self._disposed
end

---@return boolean
function OverlayEntry:remove()
    if self._disposed then
        return false
    end
    if self._overlay then
        return self._overlay:remove(self)
    end
    self._disposed = true
    self:_finalize()
    return true
end

---@return boolean
function OverlayEntry:dispose()
    return self:remove()
end

---@param visible boolean
---@return boolean
function OverlayEntry:set_visible(visible)
    if self._disposed then
        return false
    end
    if type(visible) ~= 'boolean' then
        raise(std.TypeError('OverlayEntry.visible must be a boolean'))
    end
    if self.visible == visible then
        return false
    end
    self.visible = visible
    if self._overlay then
        self._overlay:_entry_changed(self)
    end
    return true
end

---@param opaque boolean
---@return boolean
function OverlayEntry:set_opaque(opaque)
    if self._disposed then
        return false
    end
    if type(opaque) ~= 'boolean' then
        raise(std.TypeError('OverlayEntry.opaque must be a boolean'))
    end
    if self.opaque == opaque then
        return false
    end
    self.opaque = opaque
    if self._overlay then
        self._overlay:_entry_changed(self)
    end
    return true
end

---@param maintain_state boolean
---@return boolean
function OverlayEntry:set_maintain_state(maintain_state)
    if self._disposed then
        return false
    end
    if type(maintain_state) ~= 'boolean' then
        raise(std.TypeError('OverlayEntry.maintain_state must be a boolean'))
    end
    if self.maintain_state == maintain_state then
        return false
    end
    self.maintain_state = maintain_state
    if self._overlay then
        self._overlay:_entry_changed(self)
    end
    return true
end

---@return boolean
function OverlayEntry:mark_needs_build()
    if self._overlay then
        self._overlay:_entry_changed(self)
        return true
    end
    return false
end

---@param state OverlayState
function OverlayEntry:_attach(state)
    if self._disposed then
        raise(std.RuntimeError('cannot attach a disposed OverlayEntry'))
    end
    if self._overlay and self._overlay ~= state then
        raise(std.RuntimeError('OverlayEntry is already attached to an Overlay'))
    end
    self._overlay = state
end

---@param state OverlayState
function OverlayEntry:_detach(state)
    if self._overlay == state then
        self._overlay = nil
    end
end

---@param mounted boolean
function OverlayEntry:_set_mounted(mounted)
    self._mounted = mounted
end

-- == mounted entry widget ===================================================

---@class _OverlayEntryWidgetOptions
---@field entry         OverlayEntry
---@field paint_visible boolean
---@field key           any?

---@class OverlayEntryWidget: StatefulWidget
---@field entry         OverlayEntry
---@field paint_visible boolean
---@overload fun(options: _OverlayEntryWidgetOptions): self
local OverlayEntryWidget = std.class.new('OverlayEntryWidget', StatefulWidget)

---@param options _OverlayEntryWidgetOptions
function OverlayEntryWidget:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('OverlayEntryWidget expects an options table'))
    end
    self.key = options.key or options.entry.key
    self.entry = options.entry
    self.paint_visible = options.paint_visible
    if not std.isinstance(self.entry, OverlayEntry) then
        raise(std.TypeError('OverlayEntryWidget.entry must be an OverlayEntry'))
    end
end

---@class OverlayEntryMountState: State
---@field widget OverlayEntryWidget
---@field entry  OverlayEntry?
---@overload fun(): self
local OverlayEntryMountState = std.class.new('OverlayEntryMountState', State)

function OverlayEntryMountState:__init()
    std.super(OverlayEntryMountState, self, State).__init(self)
    self.entry = nil
end

function OverlayEntryMountState:init_state()
    local entry = self.widget.entry --[[@as OverlayEntry]]
    self.entry = entry
    entry:_set_mounted(true)
end

---@param old_widget OverlayEntryWidget
function OverlayEntryMountState:did_update_widget(old_widget)
    local old = old_widget --[[@as OverlayEntryWidget]]
    local next_widget = self.widget --[[@as OverlayEntryWidget]]
    local next_entry = next_widget.entry
    if old.entry ~= next_entry then
        old.entry:_set_mounted(false)
        next_entry:_set_mounted(true)
        self.entry = next_entry
    end
end

function OverlayEntryMountState:dispose()
    if self.entry then
        local entry = self.entry
        entry:_set_mounted(false)
        local owner = self.context and self.context.owner
        if owner then
            owner:after_finalize(function ()
                entry:_finalize()
            end)
        else
            entry:_finalize()
        end
        self.entry = nil
    end
end

---@param context Element
---@return Widget?
function OverlayEntryMountState:build(context)
    local widget = self.widget --[[@as OverlayEntryWidget]]
    local child = builder_mod.call_context(widget.entry.builder, context, 'OverlayEntry.builder')
    return Offstage({
        offstage = not widget.paint_visible,
        child = child
    })
end

---@return OverlayEntryMountState
function OverlayEntryWidget:create_state()
    return OverlayEntryMountState()
end

-- == scope ==================================================================

---@class _OverlayScopeOptions
---@field state OverlayState
---@field child Widget?
---@field key   any?

---@class OverlayScope: InheritedWidget
---@field state OverlayState
---@field child Widget?
---@overload fun(options: _OverlayScopeOptions): self
local OverlayScope = std.class.new('OverlayScope', InheritedWidget)
local OverlayScopeClass = OverlayScope --[[@as std.class]]

---@param options _OverlayScopeOptions
function OverlayScope:__init(options)
    if type(options) ~= 'table' then
        raise(std.TypeError('OverlayScope expects an options table'))
    end
    self.key = options.key
    self.state = options.state
    self.child = options.child
    if self.state == nil then
        raise(std.TypeError('OverlayScope.state is required'))
    end
end

---@param old_widget OverlayScope
---@return boolean
function OverlayScope:update_should_notify(old_widget)
    return self.state ~= old_widget.state
end

---@param context BuildContext
---@return OverlayState
function OverlayScope.of(context)
    if context == nil or type(context.depend_on_inherited_widget_of_exact_type) ~= 'function' then
        raise(std.TypeError('Overlay lookup expects a BuildContext'))
    end
    local state = OverlayScope.maybe_of(context)
    if state == nil then
        raise(std.RuntimeError('no Overlay ancestor was found'))
    end
    return state
end

---@param context BuildContext
---@return OverlayState?
function OverlayScope.maybe_of(context)
    local scope = context:depend_on_inherited_widget_of_exact_type(OverlayScopeClass) --[[@as OverlayScope?]]
    return scope and scope.state
end

---@class OverlayPortal
---@field anchor  RenderObject
---@field source  RenderObject
---@field content RenderObject

---@class RenderPortalSlot: RenderObject
---@field portals OverlayPortal[]
---@field overlay RenderOverlayStack
---@overload fun(overlay: RenderOverlayStack): self
local RenderPortalSlot = std.class.new('RenderPortalSlot', RenderObject)

---@param overlay RenderOverlayStack
function RenderPortalSlot:__init(overlay)
    RenderObject.__init(self)
    self.is_repaint_boundary = true
    self.overlay = overlay
    self.portals = {}
end

function RenderPortalSlot:_set_owner(owner)
    RenderObject._set_owner(self, owner)
    for _, portal in ipairs(self.portals) do
        portal.content:_set_owner(owner)
    end
end

function RenderPortalSlot:__paint(context, offset)
    local overlay = self.overlay
    for _, portal in ipairs(self.portals) do
        local anchor = portal.anchor
        context:paint_child(portal.content, Offset.zero(), function (canvas, paint)
            local transform = anchor:paint_transform_to(overlay)
            if not transform then
                return
            end
            context_mod.with_canvas_save(canvas, function ()
                canvas:clip_rect(Rect.from_offset_size(offset, overlay.size))
                canvas:translate(offset.x + transform.tx, offset.y + transform.ty)
                canvas:scale(transform.a, transform.d)
                paint()
            end)
        end)
    end
end

---@class RenderOverlayStack: RenderStack
---@field slots table<RenderObject, RenderPortalSlot>
---@overload fun(): self
local RenderOverlayStack = std.class.new('RenderOverlayStack', RenderStack)

function RenderOverlayStack:__init()
    RenderStack.__init(self)
    self.is_repaint_boundary = true
    self.slots = {}
end

---@param source RenderObject
---@return RenderPortalSlot
function RenderOverlayStack:_slot(source)
    local slot = self.slots[source]
    if not slot then
        slot = RenderPortalSlot(self)
        slot.parent = self
        slot:_set_owner(self.owner)
        self.slots[source] = slot
    end
    return slot
end

---@param portal OverlayPortal
function RenderOverlayStack:show_portal(portal)
    local slot = self:_slot(portal.source)
    portal.content.parent = slot
    portal.content:_set_owner(self.owner)
    slot.portals[#slot.portals + 1] = portal
    slot:mark_needs_paint()
end

---@param portal OverlayPortal
function RenderOverlayStack:hide_portal(portal)
    local slot = self.slots[portal.source]
    if not slot then
        return
    end
    for i, current in ipairs(slot.portals) do
        if current == portal then
            table.remove(slot.portals, i)
            portal.content.parent = nil
            portal.content:_set_owner(nil)
            slot:mark_needs_paint()
            return
        end
    end
end

function RenderOverlayStack:_set_owner(owner)
    RenderStack._set_owner(self, owner)
    for _, slot in pairs(self.slots) do
        slot:_set_owner(owner)
    end
end

function RenderOverlayStack:set_children(children)
    RenderStack.set_children(self, children)
    for source, slot in pairs(self.slots) do
        if source.parent ~= self then
            slot.parent = nil
            slot:_set_owner(nil)
            self.slots[source] = nil
        end
    end
end

function RenderOverlayStack:__paint(context, offset)
    for _, child in ipairs(self._children) do
        context:paint_child(
            child,
            (offset + child.parent_data.offset) --[[@as Offset]]
        )
        context:paint_child(self:_slot(child), offset)
    end
end

---@class OverlayStack: Stack
---@overload fun(options: _StackOptions): self
local OverlayStack = std.class.new('OverlayStack', Stack)

function OverlayStack:create_render_object()
    return RenderOverlayStack()
end

-- == overlay ================================================================

---@class _OverlayOptions
---@field initial_entries OverlayEntry[]?
---@field on_plan         fun(plan: OverlayPlan)?
---@field key             any?

---@class Overlay: StatefulWidget
---@field initial_entries OverlayEntry[]
---@field on_plan         fun(plan: OverlayPlan)?
---@overload fun(options?: _OverlayOptions): self
local Overlay = std.class.new('Overlay', StatefulWidget)

---@param options _OverlayOptions?
function Overlay:__init(options)
    options = options or {}
    self.key = options.key
    self.initial_entries = copy_array(options.initial_entries)
    self.on_plan = options.on_plan
    if self.on_plan ~= nil and type(self.on_plan) ~= 'function' then
        raise(std.TypeError('Overlay.on_plan must be a function'))
    end
end

---@class OverlayPlanEntry
---@field entry    OverlayEntry
---@field index    integer
---@field visible  boolean
---@field occluded boolean
---@field paint    boolean
---@field input    boolean
---@field mounted  boolean

---@class OverlayPlan
---@field generation integer
---@field entries    OverlayPlanEntry[]

---@class OverlayState: State
---@field widget     Overlay
---@field entries    OverlayEntry[]
---@field generation integer
---@field last_plan  OverlayPlan?
---@overload fun(): self
local OverlayState = std.class.new('OverlayState', State)

function OverlayState:__init()
    std.super(OverlayState, self, State).__init(self)
    self.entries = {}
    self.generation = 0
    self.last_plan = nil
end

function OverlayState:init_state()
    local widget = self.widget --[[@as Overlay]]
    for _, entry in ipairs(widget.initial_entries) do
        self:_attach_entry(entry)
    end
    self:_notify_plan()
end

---@param old_widget Overlay
function OverlayState:did_update_widget(old_widget)
    local widget = self.widget --[[@as Overlay]]
    self:_sync_initial_entries(widget.initial_entries)
    if old_widget.on_plan ~= widget.on_plan then
        self:_notify_plan()
    end
end

---@param entries OverlayEntry[]
function OverlayState:_sync_initial_entries(entries)
    entries = copy_array(entries)
    local seen = {}
    for _, entry in ipairs(entries) do
        if not std.isinstance(entry, OverlayEntry) then
            raise(std.TypeError('Overlay entries must be OverlayEntry values'))
        end
        if seen[entry] then
            raise(std.ValueError('Overlay entries cannot contain duplicates'))
        end
        seen[entry] = true
    end

    local current = {}
    for _, entry in ipairs(self.entries) do
        current[entry] = true
        if not seen[entry] then
            entry:_detach(self)
            entry:_mark_removed()
            if not entry:is_mounted() then
                entry:_finalize()
            end
        end
    end
    for _, entry in ipairs(entries) do
        if not current[entry] then
            entry:_attach(self)
        end
    end
    self.entries = entries
    self.generation = self.generation + 1
    self:_notify_plan()
end

---@param entry OverlayEntry
function OverlayState:_attach_entry(entry)
    if not std.isinstance(entry, OverlayEntry) then
        raise(std.TypeError('Overlay entries must be OverlayEntry values'))
    end
    entry:_attach(self)
    self.entries[#self.entries + 1] = entry
end

---@param entry OverlayEntry
---@return boolean
---@param index integer?
function OverlayState:insert(entry, index)
    if not std.isinstance(entry, OverlayEntry) then
        raise(std.TypeError('Overlay.insert expects an OverlayEntry'))
    end
    if entry:is_attached() then
        raise(std.RuntimeError('OverlayEntry is already attached to an Overlay'))
    end
    if index == nil then
        index = #self.entries + 1
    end
    if type(index) ~= 'number' or index < 1 or index > #self.entries + 1 or index % 1 ~= 0 then
        raise(std.ValueError('Overlay.insert index must be an entry position'))
    end
    entry:_attach(self)
    table.insert(self.entries, index, entry)
    self:_changed()
    return true
end

---@param entry OverlayEntry
---@return boolean
function OverlayState:remove(entry)
    for index, current in ipairs(self.entries) do
        if current == entry then
            table.remove(self.entries, index)
            entry:_detach(self)
            entry:_mark_removed()
            if not entry:is_mounted() then
                entry:_finalize()
            end
            self:_changed()
            return true
        end
    end
    return false
end

---@param entries OverlayEntry[]
function OverlayState:rearrange(entries)
    entries = copy_array(entries)
    local seen = {}
    for _, entry in ipairs(entries) do
        if not std.isinstance(entry, OverlayEntry) or not entry:is_attached_to(self) then
            raise(std.ValueError('Overlay.rearrange expects attached OverlayEntry values'))
        end
        if seen[entry] then
            raise(std.ValueError('Overlay.rearrange cannot contain duplicates'))
        end
        seen[entry] = true
    end
    if #entries ~= #self.entries then
        raise(std.ValueError('Overlay.rearrange must include every attached entry'))
    end
    self.entries = entries
    self:_changed()
end

---@return OverlayEntry[]
function OverlayState:entries_snapshot()
    return copy_array(self.entries)
end

---@param entry OverlayEntry
function OverlayState:_entry_changed(entry)
    if entry:is_attached_to(self) then
        self:_changed()
    end
end

function OverlayState:_changed()
    self.generation = self.generation + 1
    self:_notify_plan()
    if self:is_mounted() then
        self:set_state()
    end
end

function OverlayState:_notify_plan()
    local occluded = false
    local status = {}
    for index = #self.entries, 1, -1 do
        local entry = self.entries[index]
        local paint = entry.visible and not occluded
        local keep = entry.visible or entry.maintain_state
        status[index] = {
            entry = entry,
            index = index,
            visible = entry.visible,
            occluded = occluded,
            paint = paint,
            input = paint,
            mounted = entry:is_mounted(),
            keep = keep
        }
        if entry.visible and entry.opaque then
            occluded = true
        end
    end
    local entries = {}
    for index, item in ipairs(status) do
        item.keep = nil
        entries[#entries + 1] = item
    end
    local plan = { generation = self.generation, entries = entries }
    self.last_plan = plan
    local callback = self.widget and self.widget.on_plan
    if callback then
        callback(plan)
    end
end

---@return Widget?
function OverlayState:build()
    local occluded = false
    local children = {}
    for index = #self.entries, 1, -1 do
        local entry = self.entries[index]
        local paint_visible = entry.visible and not occluded
        if (entry.visible and not occluded) or entry.maintain_state then
            children[index] = OverlayEntryWidget({
                entry = entry,
                paint_visible = paint_visible,
                key = entry.key
            })
        end
        if entry.visible and entry.opaque then
            occluded = true
        end
    end
    local ordered = {}
    for index = 1, #self.entries do
        if children[index] then
            ordered[#ordered + 1] = children[index]
        end
    end
    return OverlayScope({
        state = self,
        child = OverlayStack({ children = ordered })
    })
end

function OverlayState:dispose()
    local owner = self.context and self.context.owner
    for _, entry in ipairs(self.entries) do
        entry:_detach(self)
        entry:_mark_removed()
        if not entry:is_mounted() then
            if owner then
                owner:after_finalize(function ()
                    entry:_finalize()
                end)
            else
                entry:_finalize()
            end
        end
    end
    self.entries = {}
    self.last_plan = nil
end

---@return OverlayState
function Overlay:create_state()
    return OverlayState()
end

---@param context BuildContext
---@return OverlayState
function Overlay.of(context)
    return OverlayScope.of(context)
end

-- `Theatre` is the plan's semantic name for the one logical Overlay runtime;
-- it deliberately remains the same class object rather than a second facade.
local Theatre = Overlay

M.OverlayEntry = OverlayEntry
M.OverlayEntryWidget = OverlayEntryWidget
M.OverlayEntryMountState = OverlayEntryMountState
M.OverlayScope = OverlayScope
M.Overlay = Overlay
M.OverlayState = OverlayState
M.Theatre = Theatre

return M
