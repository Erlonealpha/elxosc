-- Private boundary recorder. No backend imports or public display-list surface.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local canvas_mod = require 'src.painting.canvas'

local pairs = pairs
local ipairs = ipairs
local type = type
local getmetatable = debug.getmetatable
local setmetatable = setmetatable
local rawget = rawget
local select = select
local unpack = unpack
local pcall = pcall
local error = error

---@class mod.src.render.retained_paint
local M = {}
local unsupported_operation = {}

---@type table<table, true>
local value_classes = {}
---@type table<table, table<string, function>>
local value_methods = {}
for _, entry in ipairs({
    { 'src.foundation.geometry', 'Offset' },
    { 'src.foundation.geometry', 'Size' },
    { 'src.foundation.geometry', 'Rect' },
    { 'src.foundation.geometry', 'EdgeInsets' },
    { 'src.foundation.color', 'Color' },
    { 'src.layout.constraints', 'Constraints' },
    { 'src.painting.paint', 'Paint' },
    { 'src.painting.text_paint', 'TextPaint' },
    { 'src.painting.path', 'Path' },
    { 'src.text.text_style', 'TextStyle' },
    { 'src.text.paragraph', 'Paragraph' },
    { 'src.render.decorated_box', 'Decoration' }
}) do
    local cls = require(entry[1])[entry[2]]
    value_classes[cls] = true
    local methods = {}
    for name, value in pairs(cls) do
        if type(value) == 'function' then
            methods[name] = value
        end
    end
    value_methods[cls] = methods
end

---@param value any
---@param seen  table<table, true>?
---@return boolean
local function supported_value(value, seen)
    if type(value) ~= 'table' then
        return type(value) ~= 'function' and type(value) ~= 'userdata' and type(value) ~= 'thread'
    end
    seen = seen or {}
    if seen[value] then
        return true
    end
    seen[value] = true
    local cls = rawget(value, '__class')
    if cls and not value_classes[cls] or not cls and getmetatable(value) ~= nil then
        return false
    end
    if cls then
        for name, method in pairs(value_methods[cls]) do
            if value[name] ~= method then
                return false
            end
        end
    end
    for key, item in pairs(value) do
        if key ~= '__class' and not supported_value(item, seen) then
            return false
        end
    end
    return true
end

--- Copy values without invoking constructors or copying runtime classes.
---@param value any
---@param seen  table<table, table>?
---@return any
local function copy(value, seen)
    if type(value) ~= 'table' then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local result = {}
    seen[value] = result
    for key, item in pairs(value) do
        if key == '__class' then
            result[key] = item
        else
            result[key] = copy(item, seen)
        end
    end
    return setmetatable(result, getmetatable(value))
end

---@param left  any
---@param right any
---@param seen  table<table, table>?
---@return boolean
local function equal(left, right, seen)
    if type(left) ~= type(right) then
        return false
    end
    if type(left) ~= 'table' then
        return left == right
    end
    if getmetatable(left) ~= getmetatable(right) then
        return false
    end
    seen = seen or {}
    if seen[left] then
        return seen[left] == right
    end
    seen[left] = right
    for key, value in pairs(left) do
        if key == '__class' then
            if value ~= rawget(right, key) then
                return false
            end
        elseif not equal(value, rawget(right, key), seen) then
            return false
        end
    end
    for key in pairs(right) do
        if rawget(left, key) == nil then
            return false
        end
    end
    return true
end

---@param value any
---@param seen  table<table, true>?
---@return integer
local function bytes(value, seen)
    if type(value) == 'string' then
        return #value
    end
    if type(value) ~= 'table' then
        return 8
    end
    seen = seen or {}
    if seen[value] then
        return 0
    end
    seen[value] = true
    local total = 40
    for key, item in pairs(value) do
        if key ~= '__class' then
            total = total + 16 + bytes(key, seen) + bytes(item, seen)
        end
    end
    return total
end

---@class RetainedNodeSpec
---@field fields    string[]
---@field paint     function
---@field children  function
---@field entry     function
---@field traversal function
---@field methods   table<string, function>

---@type table<std.class, RetainedNodeSpec>
local specs = {}

---@param cls std.class
---@return table<string, function>
local function methods(cls)
    local result = {}
    local current = cls
    while current do
        for name, value in pairs(current) do
            if type(name) == 'string' and type(value) == 'function' and result[name] == nil then
                result[name] = value
            end
        end
        current = current.__parent
    end
    return result
end
local names = {
    { 'render_object', 'RenderObject', '' },
    { 'align', 'RenderAlign', 'alignment width_factor height_factor' },
    { 'constrained_box', 'RenderConstrainedBox', 'additional' },
    { 'constrained_box', 'RenderLimitedBox', 'max_width max_height' },
    { 'decorated_box', 'RenderDecoratedBox', 'decoration' },
    { 'flex', 'RenderFlex', 'direction main_alignment main_axis_size cross_alignment spacing' },
    { 'fitted_box', 'RenderFittedBox', 'fit alignment clip' },
    { 'gesture', 'RenderGesture', '' },
    { 'layout_scale_box', 'RenderLayoutScaleBox', 'scale alignment clip' },
    { 'offset_box', 'RenderOffsetBox', 'offset' },
    { 'offstage', 'RenderOffstage', 'offstage' },
    { 'opacity', 'RenderOpacity', 'opacity hidden' },
    { 'overflow_box', 'RenderUnconstrainedBox', 'alignment' },
    { 'overflow_box', 'RenderOverflowBox', 'opts alignment fit' },
    { 'padding', 'RenderPadding', 'padding' },
    { 'sized_box', 'RenderSizedBox', 'width height' },
    { 'stack', 'RenderStack', 'alignment' },
    {
        'text',
        'RenderText',
        'text style paragraph text_paint color_override shadow_color_override shadow_radius_override glow_color_override glow_radius_override clip_width'
    },
    { 'relayout_boundary', 'RenderRelayoutBoundary', '' }
}
for _, definition in ipairs(names) do
    local cls = require('src.render.' .. definition[1])[definition[2]]
    local fields = { 'size', 'parent_data' }
    for field in definition[3]:gmatch('%S+') do
        fields[#fields + 1] = field
    end
    specs[cls] = {
        fields = fields,
        paint = cls.__paint,
        children = cls.children,
        entry = cls.paint,
        traversal = cls.paint_children,
        methods = methods(cls)
    }
end

--- Boundary classes register themselves after loading, avoiding require cycles.
---@param cls std.class
function M.register_boundary(cls)
    local render_class = cls --[[@as table]]
    specs[cls] = {
        fields = { 'size', 'parent_data' },
        paint = render_class.__paint,
        children = render_class.children,
        entry = render_class.paint,
        traversal = render_class.paint_children,
        methods = methods(cls)
    }
end

---@class RetainedSource
---@field node     RenderObject
---@field values   table
---@field children RenderObject[]

--- Unknown/custom painters keep their original real Canvas path.
---@param node RenderObject
---@param out  RetainedSource[]?
---@return RetainedSource[]?
function M.sources(node, out)
    out = out or {}
    local spec = specs[node.__class]
    if not spec or node.__paint ~= spec.paint or node.children ~= spec.children or node.paint ~= spec.entry
        or node.paint_children ~= spec.traversal then
        return nil
    end
    for name, callback in pairs(spec.methods) do
        if node[name] ~= callback then
            return nil
        end
    end
    local values = {}
    for _, field in ipairs(spec.fields) do
        if not supported_value(node[field]) or bytes(node[field]) > 65536 then
            return nil
        end
        values[field] = copy(node[field])
    end
    local children = {}
    for index, child in ipairs(node:children()) do
        children[index] = child
    end
    out[#out + 1] = { node = node, values = values, children = children }
    local total = 0
    for _, source in ipairs(out) do
        total = total + bytes(source.values) + #source.children * 8 + 40
        if total > 65536 then
            return nil
        end
    end
    for _, child in ipairs(children) do
        if not M.sources(child, out) then
            return nil
        end
    end
    return out
end

---@param sources RetainedSource[]
---@return boolean
function M.fresh(sources)
    for _, source in ipairs(sources) do
        local node = source.node
        local spec = specs[node.__class]
        if node.needs_paint or not spec
            or node.__paint ~= spec.paint or node.children ~= spec.children
            or node.paint ~= spec.entry or node.paint_children ~= spec.traversal then
            return false
        end
        for name, callback in pairs(spec.methods) do
            if node[name] ~= callback then
                return false
            end
        end
        for _, field in ipairs(spec.fields) do
            if not supported_value(node[field]) or not equal(source.values[field], node[field]) then
                return false
            end
        end
        local children = node:children()
        if #children ~= #source.children then
            return false
        end
        for index, child in ipairs(children) do
            if child ~= source.children[index] or child.needs_paint then
                return false
            end
        end
    end
    return true
end

---@class RetainedOperation
---@field name   string
---@field n      integer
---@field layer  RenderObject?
---@field offset Offset?
---@field scope  PaintScope?

---@class RetainedPaintRecorder: Canvas
---@field target     Canvas?
---@field ops        RetainedOperation[]
---@field size_bytes integer
---@field supported  boolean
---@overload fun(target: Canvas?): self
local Recorder = std.class.new('RetainedPaintRecorder', canvas_mod.Canvas)

---@param target Canvas?
function Recorder:__init(target)
    self.target = target
    self.ops = {}
    self.size_bytes = 0
    self.supported = true
end

---@param name string
---@param ...  any
function Recorder:_record(name, ...)
    local target = self.target
    if target and not self.supported then
        return target[name](target, ...)
    end
    local n = select('#', ...)
    local op = { name = name, n = n }
    for index = 1, n do
        local value = select(index, ...)
        if not supported_value(value) then
            if not target then
                error(unsupported_operation, 0)
            end
            self.supported = false
        end
        op[index] = copy(value)
    end
    if not target then
        self.ops[#self.ops + 1] = op
        return
    end
    self.size_bytes = self.size_bytes + bytes(op)
    if self.size_bytes <= 65536 and #self.ops < 4096 then
        self.ops[#self.ops + 1] = op
    else
        self.supported = false
    end
    return target[name](target, ...)
end

for _, name in ipairs({
    'save',
    'restore',
    'translate',
    'scale',
    'clip_rect',
    'opacity',
    'draw_rect',
    'draw_rrect',
    'draw_path',
    'draw_line',
    'draw_text',
    'draw_image'
}) do
    Recorder[name] = function (self, ...)
        if name == 'draw_image' then
            if not self.target then
                error(unsupported_operation, 0)
            end
            self.supported = false
        end
        return self:_record(name, ...)
    end
end

---@return table?
function Recorder:_retained_state()
    return self.target and self.target:_retained_state() or nil
end

---@param ops          RetainedOperation[]
---@param canvas       Canvas
---@param paint_layer? fun(node: RenderObject, offset: Offset, scope: PaintScope?)
function M.replay(ops, canvas, paint_layer)
    local state = canvas:_retained_state()
    local depth = 0
    local ok, failure = pcall(function ()
        for _, op in ipairs(ops) do
            if op.layer and op.offset and paint_layer then
                paint_layer(op.layer, op.offset, op.scope)
            else
                local values = state and state.copy_arguments and copy(op) or op
                canvas[op.name](canvas, unpack(values, 1, values.n))
                if op.name == 'save' then
                    depth = depth + 1
                elseif op.name == 'restore' then
                    depth = depth - 1
                end
            end
        end
    end)
    if not ok then
        for _ = 1, depth do
            pcall(canvas.restore, canvas)
        end
        error(failure, 0)
    end
end

M.Recorder = Recorder
M.copy = copy
M.equal = equal
M.bytes = bytes
M.unsupported_operation = unsupported_operation
return M
