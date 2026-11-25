-- Transparent explicit layout isolation under finite tight constraints.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local object_mod = require 'src.render.render_object'

local RenderObject = object_mod.RenderObject
local Offset = geometry.Offset
local Size = geometry.Size

---@class RenderRelayoutBoundary: RenderObject
---@overload fun(child: RenderObject?): self
local RenderRelayoutBoundary = std.class.new('RenderRelayoutBoundary', RenderObject)

---@param child RenderObject?
function RenderRelayoutBoundary:__init(child)
    RenderObject.__init(self)
    self._relayout_isolation = true
    if child then
        self:adopt_child(child)
    end
end

---@param constraints Constraints
function RenderRelayoutBoundary:__perform_layout(constraints)
    local child = self._children[1]
    if child then
        child:layout(constraints)
        child.parent_data.offset = Offset.zero()
        self.size = child.size
    else
        self.size = constraints:constrain_size(Size.zero())
    end
end

---@class mod.src.render.relayout_boundary
local M = {
    RenderRelayoutBoundary = RenderRelayoutBoundary
}
return M
