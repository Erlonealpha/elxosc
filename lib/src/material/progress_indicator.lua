-- LinearProgressIndicator reports progress; it never accepts pointer input.
---@namespace elxosc
---@using elxosc
---@using elxosc.material

local std = require 'elxlibs.std'
local widget_mod = require 'src.widgets.framework'
local state_mod = require 'src.widgets.state'
local render_mod = require 'src.render.progress_indicator'
local color_mod = require 'src.foundation.color'
local theme_mod = require 'src.material.theme'

local State = state_mod.State
local Color = color_mod.Color
local Theme = theme_mod.Theme
local pairs = pairs

local RenderLinearProgressIndicator = render_mod.RenderLinearProgressIndicator
local LeafRenderObjectWidget = widget_mod.LeafRenderObjectWidget
local StatefulWidget = widget_mod.StatefulWidget

---@class material._LinearProgressIndicatorOptions: _ProgressValueOptions
---@field color            Color?
---@field background_color Color?
---@field min_height       number? default 4
---@field border_radius    number? default 2

---@param options _LinearProgressIndicatorOptions?
---@param theme   ProgressIndicatorThemeData?
---@return _RenderLinearProgressIndicatorOptions
local function normalize(options, theme)
    options = options or {}
    local color = options.color or (theme and theme.color) or Color.rgba255(70, 150, 240)
    local background_color = options.background_color or (theme and theme.background_color)
        or Color.rgba255(255, 255, 255, 45)
    local min_height = options.min_height
    if min_height == nil then
        min_height = theme and theme.min_height or 4
    end
    local border_radius = options.border_radius
    if border_radius == nil then
        border_radius = theme and theme.border_radius or 2
    end
    return render_mod.normalize({
        key = options.key,
        value = options.value,
        color = color,
        background_color = background_color,
        min_height = min_height,
        border_radius = border_radius
    })
end

---@class material.LinearProgressIndicator: StatefulWidget, _RenderLinearProgressIndicatorOptions
---@field _raw_options _LinearProgressIndicatorOptions
---@overload fun(options?: _LinearProgressIndicatorOptions): self
local LinearProgressIndicator = std.class.new('LinearProgressIndicator', StatefulWidget)

---@param options _LinearProgressIndicatorOptions?
function LinearProgressIndicator:__init(options)
    local raw = {}
    for name, value in pairs(options or {}) do
        raw[name] = value
    end
    local config = normalize(options)
    for name, value in pairs(config) do
        self[name] = value
    end
    self._raw_options = raw
end

---@class material._ProgressIndicatorOptions: _RenderLinearProgressIndicatorOptions
---@field phase number

---@class material._ProgressIndicator: LeafRenderObjectWidget, material._ProgressIndicatorOptions
---@overload fun(options: _ProgressIndicatorOptions): self
local ProgressIndicator = std.class.new('_ProgressIndicator', LeafRenderObjectWidget)

---@param options _ProgressIndicatorOptions
function ProgressIndicator:__init(options)
    for name, value in pairs(options) do
        self[name] = value
    end
end

---@return RenderLinearProgressIndicator
function ProgressIndicator:create_render_object()
    local render = RenderLinearProgressIndicator(self)
    render:set_phase(self.phase)
    return render
end

---@param render RenderLinearProgressIndicator
function ProgressIndicator:update_render_object(render)
    render:configure(self)
    render:set_phase(self.phase)
end

---@class material.LinearProgressIndicatorState: State
---@field _ticker Ticker?
---@field _phase  number
---@overload fun(): self
local LinearProgressIndicatorState = std.class.new('LinearProgressIndicatorState', State)

function LinearProgressIndicatorState:init_state()
    self._phase = 0
    self:_sync_ticker()
end

function LinearProgressIndicatorState:_sync_ticker()
    local widget = self.widget --[[@as LinearProgressIndicator]]
    if widget.value == nil then
        if not self._ticker then
            self._ticker = self:create_ticker(function (dt)
                self._phase = (self._phase + dt / 1.8) % 1
                local render = self.context and self.context:first_render_object()
                if render then
                    local indicator = render --[[@as RenderLinearProgressIndicator]]
                    indicator:set_phase(self._phase)
                end
            end)
        end
        self._ticker:start()
    elseif self._ticker then
        self._ticker:stop()
    end
end

---@param _old_widget StatefulWidget
function LinearProgressIndicatorState:did_update_widget(_old_widget)
    self:_sync_ticker()
end

function LinearProgressIndicatorState:dispose()
    if self._ticker then
        self._ticker:stop()
    end
end

---@param context Element?
---@return Widget?
function LinearProgressIndicatorState:build(context)
    local widget = self.widget --[[@as LinearProgressIndicator]]
    local scope = context and Theme.maybe_of(context) or nil
    local indicator_theme = scope and scope.data and scope.data.progress_indicator_theme or nil
    local resolved = indicator_theme and normalize(widget._raw_options, indicator_theme) or widget
    return ProgressIndicator({
        value = resolved.value,
        color = resolved.color,
        background_color = resolved.background_color,
        min_height = resolved.min_height,
        border_radius = resolved.border_radius,
        phase = self._phase
    })
end

---@return LinearProgressIndicatorState
function LinearProgressIndicator:create_state()
    return LinearProgressIndicatorState()
end

---@class mod.src.material.progress_indicator
local M = {
    LinearProgressIndicator = LinearProgressIndicator,
    normalize = normalize
}

return M
