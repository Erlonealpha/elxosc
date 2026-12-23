-- Controlled numeric selection; independent of media seek and progress reporting.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local anchor_mod = require 'src.foundation.anchor'
local geometry = require 'src.foundation.geometry'
local color_mod = require 'src.foundation.color'
local paint_mod = require 'src.painting.paint'
local path_mod = require 'src.painting.path'
local text_paint_mod = require 'src.painting.text_paint'
local text_style_mod = require 'src.text.text_style'
local text_layout_mod = require 'src.text.text_layout'
local render_mod = require 'src.render.render_object'

local ipairs = ipairs
local math = math
local string = string
local tostring = tostring
local type = type

local RenderObject = render_mod.RenderObject
local Anchor = anchor_mod.Anchor
local Color = color_mod.Color
local Paint = paint_mod.Paint
local Path = path_mod.Path
local TextPaint = text_paint_mod.TextPaint
local TextStyle = text_style_mod.TextStyle
local Offset = geometry.Offset
local Rect = geometry.Rect
local Size = geometry.Size
local raise = std.raise

local DEFAULT_HOVER_INDICATOR_COLOR = Color.rgba255(255, 255, 255, 195)
local DEFAULT_HOVER_VALUE_COLOR = Color.rgba255(244, 248, 255, 255)
local DEFAULT_HOVER_VALUE_BG = Color.rgba255(18, 26, 38, 232)
local HOVER_VALUE_TEXT_PAINT = TextPaint({ anchor = Anchor.CENTER })

---@class mod.src.render.slider
local M = {}

---@param value number?
---@param name  string
---@return number
local function finite(value, name)
    if type(value) ~= 'number' or value ~= value or value == math.huge or value == -math.huge then
        raise(std.ValueError('Slider.' .. name .. ' must be finite'))
    end
    return value --[[@as number]]
end

---@param value      number?
---@param name       string
---@param allow_zero boolean?
---@return number
local function positive(value, name, allow_zero)
    finite(value, name)
    if value < 0 or not allow_zero and value == 0 then
        raise(std.ValueError('Slider.' .. name .. ' has an invalid size'))
    end
    return value --[[@as number]]
end

---@param value Color
---@param name  string
---@return Color
local function color(value, name)
    if not dataclass.isinstance(value, Color) then
        raise(std.TypeError('Slider.' .. name .. ' must be a Color'))
    end
    return value
end

---@param value function?
---@param name  string
---@return function?
local function callback(value, name)
    if value ~= nil and type(value) ~= 'function' then
        raise(std.TypeError('Slider.' .. name .. ' must be a function'))
    end
    return value
end

---@param value number
---@return string
local function default_format_value(value)
    if math.abs(value - math.floor(value + 0.5)) < 1e-6 then
        return tostring(math.floor(value + 0.5))
    end
    local formatted = string.format('%.2f', value)
    formatted = formatted:gsub('0+$', ''):gsub('%.$', '')
    return formatted
end

---@param value         any
---@param name          string
---@param default_value boolean
---@return boolean
local function optional_boolean(value, name, default_value)
    if value == nil then
        return default_value
    end
    if type(value) ~= 'boolean' then
        raise(std.TypeError('Slider.' .. name .. ' must be a boolean'))
    end
    return value
end

---@param value    any
---@param name     string
---@param fallback Color
---@return Color
local function optional_color(value, name, fallback)
    if value == nil then
        return fallback
    end
    return color(value, name)
end

---@class _SliderInputOptions
---@field value                   number?                       controlled value; default min
---@field min                     number?                       inclusive lower bound; default 0
---@field max                     number?                       inclusive upper bound; default 1; equal bounds disable input
---@field divisions               integer?                      positive number of intervals
---@field secondary_track_value   number?                       value in the same range
---@field on_changed              fun(value: number)?           nil disables selection
---@field on_change_start         fun(value: number)?           previous controlled value
---@field on_change_end           fun(value: number)?           final drag value; also called on cancellation
---@field hit_expand              number?                       extra input bounds; default 0
---@field enabled                 boolean?                      optional explicit disable
---@field show_hover_indicator    boolean?                      draw track hover indicator tick on pointer hover
---@field show_hover_value        boolean?                      draw live value badge above hovered track position
---@field snap_hover_to_divisions boolean?                      snap hover indicator/value to discrete divisions (default true)
---@field value_formatter         (fun(value: number): string)? optional hover value formatter
---@field key                     any?

---@class _RenderSliderOptions: _SliderInputOptions
---@field active_color            Color
---@field inactive_color          Color
---@field secondary_active_color  Color
---@field thumb_color             Color
---@field disabled_active_color   Color
---@field disabled_inactive_color Color
---@field disabled_thumb_color    Color
---@field overlay_color           Color
---@field hover_indicator_color   Color?
---@field hover_value_color       Color?
---@field hover_value_background  Color?
---@field text_layout             TextLayout?
---@field height                  number
---@field track_height            number
---@field track_inset             number
---@field thumb_radius            number
---@field overlay_radius          number

---@class _RenderSliderConfig: _RenderSliderOptions
---@field min                     number
---@field max                     number
---@field value                   number
---@field hit_expand              number
---@field enabled                 boolean
---@field show_hover_indicator    boolean
---@field show_hover_value        boolean
---@field snap_hover_to_divisions boolean
---@field hover_indicator_color   Color
---@field hover_value_color       Color
---@field hover_value_background  Color

--- Normalize once at construction/update boundaries, keeping caller data untouched.
---@param options _RenderSliderOptions
---@return _RenderSliderConfig
function M.normalize(options)
    options = options or {}
    local lower = finite(options.min == nil and 0 or options.min, 'min')
    local upper = finite(options.max == nil and 1 or options.max, 'max')
    if upper < lower or upper - lower == math.huge then
        raise(std.ValueError('Slider.max must be >= min with a finite span'))
    end
    local value = finite(options.value == nil and lower or options.value, 'value')
    if value < lower or value > upper then
        raise(std.ValueError('Slider.value must be between min and max'))
    end
    local secondary = options.secondary_track_value
    if secondary ~= nil and (finite(secondary, 'secondary_track_value') < lower or secondary > upper) then
        raise(std.ValueError('Slider.secondary_track_value must be between min and max'))
    end
    local divisions = options.divisions
    if divisions ~= nil and (positive(divisions, 'divisions', false) ~= math.floor(divisions)) then
        raise(std.ValueError('Slider.divisions must be a positive integer'))
    end
    local active = color(options.active_color, 'active_color')
    return {
        key = options.key,
        min = lower,
        max = upper,
        value = value,
        divisions = divisions,
        secondary_track_value = secondary,
        on_changed = callback(options.on_changed, 'on_changed'),
        on_change_start = callback(options.on_change_start, 'on_change_start'),
        on_change_end = callback(options.on_change_end, 'on_change_end'),
        enabled = options.enabled ~= false,
        active_color = active,
        inactive_color = color(options.inactive_color, 'inactive_color'),
        secondary_active_color = color(options.secondary_active_color, 'secondary_active_color'),
        thumb_color = color(options.thumb_color, 'thumb_color'),
        disabled_active_color = color(options.disabled_active_color, 'disabled_active_color'),
        disabled_inactive_color = color(options.disabled_inactive_color, 'disabled_inactive_color'),
        disabled_thumb_color = color(options.disabled_thumb_color, 'disabled_thumb_color'),
        overlay_color = color(options.overlay_color, 'overlay_color'),
        show_hover_indicator = optional_boolean(options.show_hover_indicator, 'show_hover_indicator', false),
        show_hover_value = optional_boolean(options.show_hover_value, 'show_hover_value', false),
        snap_hover_to_divisions = optional_boolean(options.snap_hover_to_divisions, 'snap_hover_to_divisions', true),
        hover_indicator_color = optional_color(
            options.hover_indicator_color, 'hover_indicator_color', DEFAULT_HOVER_INDICATOR_COLOR
        ),
        hover_value_color = optional_color(options.hover_value_color, 'hover_value_color', DEFAULT_HOVER_VALUE_COLOR),
        hover_value_background = optional_color(
            options.hover_value_background, 'hover_value_background', DEFAULT_HOVER_VALUE_BG
        ),
        value_formatter = callback(options.value_formatter, 'value_formatter'),
        text_layout = options.text_layout,
        height = positive(options.height, 'height', false),
        track_height = positive(options.track_height, 'track_height', false),
        track_inset = positive(options.track_inset, 'track_inset', true),
        thumb_radius = positive(options.thumb_radius, 'thumb_radius', true),
        overlay_radius = positive(options.overlay_radius, 'overlay_radius', true),
        hit_expand = positive(options.hit_expand or 0, 'hit_expand', true)
    }
end

local fields = {
    'min', 'max', 'value', 'divisions', 'secondary_track_value', 'on_changed', 'on_change_start', 'on_change_end',
    'enabled', 'active_color', 'inactive_color', 'secondary_active_color', 'thumb_color', 'disabled_active_color',
    'disabled_inactive_color', 'disabled_thumb_color', 'overlay_color', 'height', 'track_height', 'track_inset',
    'thumb_radius', 'overlay_radius', 'hit_expand', 'show_hover_indicator', 'show_hover_value',
    'snap_hover_to_divisions', 'hover_indicator_color', 'hover_value_color', 'hover_value_background', 'value_formatter',
    'text_layout'
}

---@class RenderSlider: RenderObject, _RenderSliderConfig
---@field hovered          boolean
---@field thumb_hovered    boolean
---@field dragging         boolean
---@field hover_fraction   number?
---@field _last_fraction   number?
---@field _last_sent_value number?
---@overload fun(options: _RenderSliderOptions): self
local RenderSlider = std.class.new('RenderSlider', RenderObject)

---@param options _RenderSliderOptions
function RenderSlider:__init(options)
    RenderObject.__init(self)
    self.hovered = false
    self.thumb_hovered = false
    self.dragging = false
    self.hover_fraction = nil
    self:configure(options)
end

---@return boolean
function RenderSlider:is_interactive()
    return self.enabled == true and self.on_changed ~= nil and self.min < self.max
end

---@param options _RenderSliderOptions
function RenderSlider:configure(options)
    local config = M.normalize(options)
    local was_interactive = self:is_interactive()
    if self.dragging and (config.enabled == false or config.on_changed == nil or config.min == config.max) then
        self:_end_interaction(true)
    end
    local layout_changed = self.height ~= config.height
    local input_changed = self.hit_expand ~= config.hit_expand or self.track_inset ~= config.track_inset
    local changed = false
    for _, name in ipairs(fields) do
        if self[name] ~= config[name] then
            self[name] = config[name]
            changed = true
        end
    end
    if was_interactive ~= self:is_interactive() or input_changed then
        self:mark_needs_input()
    end
    if layout_changed then
        self:mark_needs_layout()
    elseif changed then
        self:mark_needs_paint()
    end
end

---@param constraints Constraints
function RenderSlider:__perform_layout(constraints)
    local width = constraints.max_width < math.huge and constraints.max_width or 144 + self.track_inset * 2
    self.size = constraints:constrain_size(Size(width, self.height))
end

---@return Rect
function RenderSlider:track_rect()
    local inset = math.min(self.track_inset, self.size.width / 2)
    local height = math.min(self.track_height, self.size.height)
    return Rect.from_ltwh(inset, (self.size.height - height) / 2, self.size.width - inset * 2, height)
end

---@param fraction number
---@return number
function RenderSlider:_value_at(fraction)
    fraction = math.max(0, math.min(1, fraction))
    if self.divisions then
        fraction = math.floor(fraction * self.divisions + 0.5) / self.divisions
    end
    return self.min + fraction * (self.max - self.min)
end

---@param value number
---@return number
function RenderSlider:_normalized(value)
    return self.max > self.min and (value - self.min) / (self.max - self.min) or 0
end

---@param point Offset?
---@return number?
function RenderSlider:_fraction(point)
    local track = self:track_rect()
    if point == nil or track:width() <= 0 then
        return nil
    end
    return math.max(0, math.min(1, (point.x - track.left) / track:width()))
end

---@return Rect
function RenderSlider:_hit_rect()
    local track = self:track_rect()
    local center_y = self.size.height * 0.5
    local pad_x = math.max(self.overlay_radius, self.thumb_radius + 4) + self.hit_expand
    local pad_y = math.max(self.overlay_radius, self.track_height * 0.5 + 4, self.thumb_radius + 4) + self.hit_expand
    local left = math.max(-self.hit_expand, track.left - pad_x)
    local right = math.min(self.size.width + self.hit_expand, track.right + pad_x)
    local top = math.max(-self.hit_expand, center_y - pad_y)
    local bottom = math.min(self.size.height + self.hit_expand, center_y + pad_y)
    return Rect(left, top, right, bottom)
end

---@param point Offset?
---@return boolean
function RenderSlider:_is_point_on_thumb(point)
    if point == nil then
        return false
    end
    local track = self:track_rect()
    local thumb_x = track.left + track:width() * self:_normalized(self.value)
    local thumb_y = self.size.height * 0.5
    local radius = math.max(self.overlay_radius, self.thumb_radius + 4)
    local dx = point.x - thumb_x
    local dy = point.y - thumb_y
    return dx * dx + dy * dy <= radius * radius
end

---@param value number
function RenderSlider:set_value(value)
    finite(value, 'value')
    if value < self.min or value > self.max then
        raise(std.ValueError('Slider.value must be between min and max'))
    end
    if self.value ~= value then
        self.value = value
        self:mark_needs_paint()
    end
end

---@param canvas PaintingContext
---@param offset Offset
function RenderSlider:__paint(canvas, offset)
    local track = self:track_rect()
    local interactive = self:is_interactive()
    local active = interactive and self.active_color or self.disabled_active_color
    local inactive = interactive and self.inactive_color or self.disabled_inactive_color
    local thumb = interactive and self.thumb_color or self.disabled_thumb_color
    local fraction = self:_normalized(self:_value_at(self:_normalized(self.value)))
    local center_x = offset.x + track.left + fraction * track:width()
    local center_y = offset.y + self.size.height / 2
    ---@param left        number
    ---@param right       number
    ---@param paint_color Color
    local function segment(left, right, paint_color)
        if right > left then
            canvas:draw_rrect(
                Rect.from_ltwh(offset.x + left, offset.y + track.top, right - left, track:height()), track:height() / 2,
                Paint(paint_color)
            )
        end
    end
    segment(track.left, track.right, inactive)
    if self.secondary_track_value and self.secondary_track_value > self.value then
        segment(
            track.left, track.left + track:width() * self:_normalized(self.secondary_track_value),
            interactive and self.secondary_active_color or self.disabled_active_color
        )
    end
    segment(track.left, center_x - offset.x, active)
    if interactive and self.hovered
        and self.hover_fraction ~= nil and (self.show_hover_indicator or self.show_hover_value) then
        local hover_value
        if self.snap_hover_to_divisions then
            hover_value = self:_value_at(self.hover_fraction)
        else
            hover_value = self.min + (self.max - self.min) * self.hover_fraction
        end
        local hover_norm = self:_normalized(hover_value)
        local hover_x = offset.x + track.left + hover_norm * track:width()
        local track_top = offset.y + track.top
        local indicator_top = center_y - math.max(self.thumb_radius, track:height() * 0.5)
        if self.show_hover_indicator then
            local tri_h = 5
            local tri_half_w = 4
            local tip_y = track_top - 2
            local base_y = tip_y - tri_h
            local tri_path = Path()
                :move_to(hover_x, tip_y)
                :line_to(hover_x - tri_half_w, base_y)
                :line_to(hover_x + tri_half_w, base_y)
                :close()
            canvas:draw_path(tri_path, Paint(self.hover_indicator_color))
            indicator_top = math.min(indicator_top, base_y)
        end
        if self.show_hover_value then
            local measurer = self.text_layout or text_layout_mod.get_default()
            if measurer ~= nil then
                local label = self.value_formatter and self.value_formatter(hover_value)
                    or default_format_value(hover_value)
                local style = TextStyle({
                    font_size = 11,
                    bold = true,
                    color = self.hover_value_color
                })
                local paragraph = measurer:layout(label, style, math.huge)
                local pad_x = 6
                local pad_y = 2
                local pill_w = paragraph.size.width + pad_x * 2
                local pill_h = paragraph.size.height + pad_y * 2
                local pill_x = hover_x - pill_w * 0.5
                if self.size.width >= pill_w then
                    local min_x = offset.x
                    local max_x = min_x + self.size.width - pill_w
                    pill_x = math.max(min_x, math.min(max_x, pill_x))
                end
                local pill_y = indicator_top - pill_h - 3
                canvas:draw_rrect(Rect.from_ltwh(pill_x, pill_y, pill_w, pill_h), 4, Paint(self.hover_value_background))
                canvas:draw_text(
                    paragraph, Offset(pill_x + pill_w * 0.5, pill_y + pill_h * 0.5), HOVER_VALUE_TEXT_PAINT
                )
            end
        end
    end
    ---@param radius      number
    ---@param paint_color Color
    local function circle(radius, paint_color)
        if radius > 0 then
            canvas:draw_rrect(
                Rect.from_ltwh(center_x - radius, center_y - radius, radius * 2, radius * 2), radius, Paint(paint_color)
            )
        end
    end
    if interactive and (self.thumb_hovered or self.dragging) then
        circle(self.overlay_radius, self.overlay_color)
    end
    circle(self.thumb_radius, thumb)
end

---@param point Offset
---@return boolean
function RenderSlider:__hit_test_bounds(point)
    local hit = self:_hit_rect()
    return point.x >= hit.left and point.y >= hit.top and point.x < hit.right and point.y < hit.bottom
end

---@return Rect
function RenderSlider:input_region_rect()
    return self:_hit_rect()
end

---@param event PointerEventType
---@return boolean
function RenderSlider:wants_pointer(event)
    return self:is_interactive() and (event == 'down' or event == 'up' or event == 'move')
end

-- Protected lifecycle hooks let Timeline add seek phases without duplicating capture.
---@param value number
function RenderSlider:__interaction_start(value)
    if self.on_change_start then
        self.on_change_start(self:_value_at(self:_normalized(self.value)))
    end
    self:__interaction_update(value)
end

---@param value number
function RenderSlider:__interaction_update(value)
    if value ~= self._last_sent_value then
        self._last_sent_value = value
        if value ~= self.value and self.on_changed then
            self.on_changed(value)
        end
    end
end

---@param value      number
---@param _cancelled boolean
function RenderSlider:__interaction_end(value, _cancelled)
    if self.on_change_end then
        self.on_change_end(value)
    end
end

---@param cancelled boolean
function RenderSlider:_end_interaction(cancelled)
    if not self.dragging then
        return
    end
    local value = self:_value_at(self._last_fraction or self:_normalized(self.value))
    self.dragging = false
    self._last_fraction = nil
    self._last_sent_value = nil
    self:__interaction_end(value, cancelled)
    self:mark_needs_paint()
end

---@param event PointerEventType
---@param point Offset?
---@param data  any              legacy button/wheel payload
---@return boolean | DispatchResult
function RenderSlider:on_pointer(event, point, data)
    if event == 'cancel' then
        if self.hover_fraction ~= nil or self.thumb_hovered then
            self.hover_fraction = nil
            self.thumb_hovered = false
            self:mark_needs_paint()
        end
        self:_end_interaction(true)
        return false
    end
    if not self:is_interactive() then
        return false
    end
    if event == 'enter' or event == 'leave' then
        self.hovered = event == 'enter'
        self.hover_fraction = self.hovered and self:_fraction(point) or nil
        self.thumb_hovered = self.hovered and self:_is_point_on_thumb(point) or false
        self:mark_needs_paint()
    elseif event == 'down' and (data == nil or data == 'left') then
        local fraction = self:_fraction(point)
        if fraction == nil or self.dragging then
            return false
        end
        self.dragging = true
        self.hovered = true
        self.thumb_hovered = true
        self._last_fraction = fraction
        self.hover_fraction = fraction
        self._last_sent_value = nil
        self:__interaction_start(self:_value_at(fraction))
        self:mark_needs_paint()
        return true
    elseif event == 'move' then
        local fraction = self:_fraction(point)
        if self.dragging and fraction ~= nil then
            self._last_fraction = fraction
            self.hover_fraction = fraction
            self:__interaction_update(self:_value_at(fraction))
        elseif self.hovered then
            local next_thumb = self:_is_point_on_thumb(point)
            local thumb_changed = next_thumb ~= self.thumb_hovered
            local frac_changed = fraction ~= self.hover_fraction
            self.thumb_hovered = next_thumb
            self.hover_fraction = fraction
            if thumb_changed or (frac_changed and (self.show_hover_indicator or self.show_hover_value)) then
                self:mark_needs_paint()
            end
        end
    elseif event == 'up' and (data == nil or data == 'left') and self.dragging then
        self.thumb_hovered = self.hovered and self:_is_point_on_thumb(point) or false
        self:_end_interaction(false)
        return true
    end
    return false
end

M.RenderSlider = RenderSlider

return M
