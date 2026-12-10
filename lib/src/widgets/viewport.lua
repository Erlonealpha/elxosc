-- Single-child Viewport widget wrapping RenderViewport.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local viewport_mod = require 'src.render.viewport'
local widget_mod = require 'src.widgets.framework'

local RenderViewport = viewport_mod.RenderViewport
local SingleChildRenderObjectWidget = widget_mod.SingleChildRenderObjectWidget

---@class mod.src.widgets.viewport
local M = {}

---@class _ViewportOptions
---@field child              Widget?
---@field axis               ScrollAxis?
---@field scroll_offset      number?
---@field clip               boolean?
---@field on_metrics_changed (fun(viewport_dimension: number, content_dimension: number))?
---@field on_wheel           (fun(self: RenderViewport, delta: number, event: PointerEvent?): boolean | DispatchResult?)?
---@field key                any?

---@class Viewport: SingleChildRenderObjectWidget
---@field axis               ScrollAxis
---@field scroll_offset      number
---@field clip               boolean
---@field on_metrics_changed (fun(viewport_dimension: number, content_dimension: number))?
---@field on_wheel           (fun(self: RenderViewport, delta: number, event: PointerEvent?): boolean | DispatchResult?)?
---@overload fun(options?: _ViewportOptions): self
local Viewport = std.class.new('Viewport', SingleChildRenderObjectWidget)

---@param options _ViewportOptions?
function Viewport:__init(options)
    options = options or {}
    self.key = options.key
    self.child = options.child
    self.axis = options.axis or 'vertical'
    self.scroll_offset = options.scroll_offset or 0
    self.clip = options.clip ~= false
    self.on_metrics_changed = options.on_metrics_changed
    self.on_wheel = options.on_wheel
end

---@return RenderViewport
function Viewport:create_render_object()
    return RenderViewport({
        axis = self.axis,
        scroll_offset = self.scroll_offset,
        clip = self.clip,
        on_metrics_changed = self.on_metrics_changed,
        on_wheel = self.on_wheel
    })
end

---@param render_object RenderViewport
function Viewport:update_render_object(render_object)
    render_object.on_metrics_changed = self.on_metrics_changed
    render_object:set_axis(self.axis)
    render_object:set_clip(self.clip)
    render_object:set_on_wheel(self.on_wheel)
    render_object:set_scroll_offset(self.scroll_offset)
end

M.Viewport = Viewport

return M
