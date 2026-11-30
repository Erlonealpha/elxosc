-- Private retained logical drawing inside the current owner's single Canvas.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local object_mod = require 'src.render.render_object'
local context_mod = require 'src.render.painting_context'
local retained = require 'src.render.retained_paint'

local RenderObject = object_mod.RenderObject
local PaintingContext = context_mod.PaintingContext
local Offset = geometry.Offset
local Size = geometry.Size
local pcall = pcall
local error = error
local ipairs = ipairs

---@class RenderRepaintBoundary: RenderObject
---@field private _retained_ops     RetainedOperation[]?
---@field private _retained_sources RetainedSource[]?
---@field private _retained_key     table?
---@field private _retained_size    integer
---@field private _retained_owner   RenderOwner?
---@field private _retained_ready   boolean
---@overload fun(child: RenderObject?): self
local RenderRepaintBoundary = std.class.new('RenderRepaintBoundary', RenderObject)

---@param child RenderObject?
function RenderRepaintBoundary:__init(child)
    RenderObject.__init(self)
    self.is_repaint_boundary = true
    self._retained_ops = nil
    self._retained_sources = nil
    self._retained_key = nil
    self._retained_size = 0
    self._retained_owner = nil
    self._retained_ready = false
    if child then
        self:adopt_child(child)
    end
end

function RenderRepaintBoundary:_release_retained()
    local owner = self._retained_owner
    if owner then
        owner:release_retained(self._retained_size, #(self._retained_ops or {}))
    end
    self._retained_ops = nil
    self._retained_sources = nil
    self._retained_key = nil
    self._retained_size = 0
    self._retained_owner = nil
    self._retained_ready = false
end

---@param owner RenderOwner?
function RenderRepaintBoundary:_set_owner(owner)
    if self.owner ~= owner then
        self:_release_retained()
    end
    RenderObject._set_owner(self, owner)
end

function RenderRepaintBoundary:mark_needs_paint()
    if self.owner and self.owner:uses_paint_layers() then
        RenderObject.mark_needs_paint(self)
        self._retained_ready = false
        return
    end
    self.needs_paint = true
    self._retained_ready = false
    local parent = self.parent
    while parent do
        if parent._release_retained then
            parent:mark_needs_paint()
            return
        end
        parent = parent.parent
    end
    if self.owner then
        self.owner:mark_needs_paint()
    end
end

---@param constraints Constraints
function RenderRepaintBoundary:__perform_layout(constraints)
    self._retained_ready = false
    local child = self._children[1]
    if child then
        child:layout(constraints, true)
        child.parent_data.offset = Offset.zero()
        self.size = child.size
    else
        self.size = constraints:constrain_size(Size.zero())
    end
end

---@param context PaintingContext
---@param offset  Offset
function RenderRepaintBoundary:__paint(context, offset)
    if context:is_recording_layers() then
        self:paint_children(context, offset)
        return
    end
    local canvas = context.canvas
    local state = canvas:_retained_state()
    local key = state and { state = state, offset = offset, size = self.size } or nil
    if self._retained_ready and self._retained_ops and self._retained_sources and key
        and retained.equal(self._retained_key, key) and retained.fresh(self._retained_sources) then
        retained.replay(self._retained_ops, canvas)
        return
    end
    self:_release_retained()
    local child = self._children[1]
    if not child then
        return
    end
    local sources = key and retained.sources(child) or nil
    if not sources then
        context:paint_child(child, offset)
        return
    end
    local recorder = retained.Recorder(canvas)
    local ok, failure = pcall(child.paint, child, PaintingContext(recorder), offset)
    if not ok then
        self:mark_needs_paint()
        error(failure, 0)
    end
    local size_bytes = recorder.size_bytes + retained.bytes(key)
    for _, source in ipairs(sources) do
        size_bytes = size_bytes + retained.bytes(source.values) + #source.children * 8 + 40
    end
    local owner = self.owner
    if recorder.supported and not self.needs_paint and size_bytes <= 65536
        and (not owner or owner:reserve_retained(size_bytes, #recorder.ops)) then
        self._retained_ops = recorder.ops
        self._retained_sources = sources
        self._retained_key = retained.copy(key)
        self._retained_size = size_bytes
        self._retained_ready = true
        self._retained_owner = owner
    end
end

retained.register_boundary(RenderRepaintBoundary)

---@class mod.src.render.repaint_boundary
local M = {
    RenderRepaintBoundary = RenderRepaintBoundary
}
return M
