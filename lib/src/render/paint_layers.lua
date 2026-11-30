-- Private logical layers for a single RenderOwner and its output Canvas.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local context_mod = require 'src.render.painting_context'
local retained = require 'src.render.retained_paint'

local Offset = geometry.Offset
local PaintingContext = context_mod.PaintingContext
local Recorder = retained.Recorder

---@class PaintLayer
---@field offset   Offset
---@field ops      RetainedOperation[]
---@field children RetainedOperation[]

---@class PaintLayers: std.object
---@field private _layers    table<RenderObject, PaintLayer>
---@field private _dirty     table<RenderObject, true>
---@field private _recording RenderObject?
---@field private _full      boolean
---@field private _fallback  boolean
---@overload fun(): self
local PaintLayers = std.class.new('PaintLayers')

function PaintLayers:__init()
    self:reset()
end

function PaintLayers:reset()
    self._layers = {}
    self._dirty = {}
    self._recording = nil
    self._full = true
    self._fallback = false
end

function PaintLayers:invalidate()
    self._full = true
end

---@param node RenderObject
---@return boolean
function PaintLayers:contains(node)
    return self._layers[node] ~= nil or self._recording == node
end

---@param node RenderObject
function PaintLayers:mark(node)
    self._dirty[node] = true
end

---@param node RenderObject
function PaintLayers:forget(node)
    self._layers[node] = nil
    self._dirty[node] = nil
end

---@param node   RenderObject
---@param offset Offset
---@return PaintLayer
function PaintLayers:_record(node, offset)
    self._recording = node
    local recorder = Recorder()
    ---@type RetainedOperation[]
    local children = {}
    local context = PaintingContext(recorder, nil, function (child, child_offset, scope)
        if (not child.is_repaint_boundary and not scope) or child.owner ~= node.owner then
            return false
        end
        local entry = {
            name = 'layer',
            n = 0,
            layer = child,
            offset = Offset(child_offset.x, child_offset.y),
            scope = scope
        }
        recorder.ops[#recorder.ops + 1] = entry
        children[#children + 1] = entry
        return true
    end)
    node:paint(context, Offset(offset.x, offset.y))
    self._recording = nil
    return { offset = offset, ops = recorder.ops, children = children }
end

---@param root   RenderObject
---@param canvas Canvas
---@return boolean recorded
function PaintLayers:paint(root, canvas)
    if self._fallback or not canvas:_retained_state() then
        self._full = true
        self._layers = {}
        self._dirty = {}
        return false
    end
    local owner = root.owner
    local dirty, full = self._dirty, self._full
    self._dirty = {}
    self._full = false
    ---@type table<RenderObject, PaintLayer>
    local staged = {}
    ---@type table<RenderObject, PaintLayer>
    local scene = {}

    ---@param node   RenderObject
    ---@param offset Offset
    local function resolve(node, offset)
        if node.owner ~= owner then
            return
        end
        local layer = scene[node]
        if layer then
            if layer.offset ~= offset then
                error(retained.unsupported_operation, 0)
            end
            return
        end
        layer = staged[node] or self._layers[node]
        if not layer or layer.offset ~= offset or not staged[node] and (full or dirty[node] or node.needs_paint) then
            layer = self:_record(node, offset)
        end
        scene[node] = layer
        for _, entry in ipairs(layer.children) do
            resolve(assert(entry.layer), assert(entry.offset))
        end
    end

    ---@param node    RenderObject
    ---@param _offset Offset?
    ---@param scope   PaintScope?
    local function compose(node, _offset, scope)
        local layer = scene[node]
        if layer then
            if scope then
                scope(canvas, function ()
                    retained.replay(layer.ops, canvas, compose)
                end)
            else
                retained.replay(layer.ops, canvas, compose)
            end
        end
    end

    local ok, failure = pcall(function ()
        -- If an ancestor will rebuild, let its new references decide whether
        -- the layer still paints and which offset it should use.
        ---@type { node: RenderObject, depth: integer } []
        local ready = {}
        if not full then
            for node in pairs(dirty) do
                if node.owner == owner and self._layers[node] then
                    local parent, depth = node.parent, 0
                    while parent and not dirty[parent] and not parent.needs_paint do
                        depth = depth + 1
                        parent = parent.parent
                    end
                    if parent == nil then
                        ready[#ready + 1] = { node = node, depth = depth }
                    end
                end
            end
        end
        table.sort(ready, function (left, right)
            return left.depth > right.depth
        end)
        for _, entry in ipairs(ready) do
            local layer = self._layers[entry.node]
            if layer and entry.node.owner == owner then
                staged[entry.node] = self:_record(entry.node, layer.offset)
            end
        end
        resolve(root, Offset.zero())
        compose(root)
    end)
    self._recording = nil
    if not ok then
        if failure == retained.unsupported_operation then
            self:reset()
            self._fallback = true
            return false
        end
        for node in pairs(dirty) do
            if node.owner == owner then
                self:mark(node)
            end
        end
        self._full = self._full or full
        error(failure, 0)
    end
    self._layers = scene
    return true
end

---@class mod.src.render.paint_layers
local M = {
    PaintLayers = PaintLayers
}

return M
