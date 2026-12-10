-- Single-child scrolling container combining Scrollable + Viewport + optional Padding.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local padding_mod = require 'src.widgets.padding'
local scrollable_mod = require 'src.widgets.scrollable'
local viewport_mod = require 'src.widgets.viewport'

local StatelessWidget = widget_mod.StatelessWidget
local Padding = padding_mod.Padding
local Scrollable = scrollable_mod.Scrollable
local Viewport = viewport_mod.Viewport

---@class mod.src.widgets.single_child_scroll_view
local M = {}

---@class _SingleChildScrollViewOptions
---@field child                    Widget?
---@field axis                     ScrollAxis?
---@field controller               ScrollController?
---@field padding                  EdgeInsets?
---@field clip                     boolean?
---@field wheel_step               number?
---@field smooth_scroll            boolean?
---@field smooth_duration          number?
---@field consume_boundary_wheel   boolean?
---@field propagate_boundary_wheel boolean?
---@field key                      any?

---@class SingleChildScrollView: StatelessWidget
---@field child                    Widget?
---@field axis                     ScrollAxis
---@field controller               ScrollController?
---@field padding                  EdgeInsets?
---@field clip                     boolean
---@field wheel_step               number?
---@field smooth_scroll            boolean?
---@field smooth_duration          number?
---@field consume_boundary_wheel   boolean?
---@field propagate_boundary_wheel boolean?
---@overload fun(options?: _SingleChildScrollViewOptions): self
local SingleChildScrollView = std.class.new('SingleChildScrollView', StatelessWidget)

---@param options _SingleChildScrollViewOptions?
function SingleChildScrollView:__init(options)
    options = options or {}
    self.key = options.key
    self.child = options.child
    self.axis = options.axis or 'vertical'
    self.controller = options.controller
    self.padding = options.padding
    self.clip = options.clip ~= false
    self.wheel_step = options.wheel_step
    self.smooth_scroll = options.smooth_scroll
    self.smooth_duration = options.smooth_duration
    self.consume_boundary_wheel = options.consume_boundary_wheel
    self.propagate_boundary_wheel = options.propagate_boundary_wheel
end

---@return Widget
function SingleChildScrollView:build()
    local content = self.child
    if content ~= nil and self.padding ~= nil then
        content = Padding(content, { padding = self.padding })
    end
    return Scrollable({
        axis = self.axis,
        controller = self.controller,
        wheel_step = self.wheel_step,
        smooth_scroll = self.smooth_scroll,
        smooth_duration = self.smooth_duration,
        consume_boundary_wheel = self.consume_boundary_wheel,
        propagate_boundary_wheel = self.propagate_boundary_wheel,
        viewport_builder = function (_context, position, on_wheel)
            return Viewport({
                axis = self.axis,
                scroll_offset = position.pixels,
                clip = self.clip,
                on_metrics_changed = function (viewport_dim, content_dim)
                    position:apply_viewport_dimensions(viewport_dim, content_dim)
                end,
                on_wheel = on_wheel,
                child = content
            })
        end
    })
end

M.SingleChildScrollView = SingleChildScrollView

return M
