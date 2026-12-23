-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- ASS `Canvas` backend.
--
-- Turns drawing calls into ASS override text, one line per event, exactly the
-- shape `osd-overlay`'s `ass-events` wants (each line becomes the `Text` of a
-- `Dialogue` event, so no `Dialogue:` prefix and no script header).
--
-- Conventions follow uosc's `lib/ass.lua` (the battle tested reference for
-- ASS UIs), themselves verified against mpv's `sub/osd_libass.c` /
-- `player/lua/assdraw.lua`:
--   * events   -> `\pos(0,0)\rDefault\an7\blur0`, then *absolute* coordinates
--                 (libass does not re-anchor drawings to their bounding box)
--   * drawing  -> `\p<n>` in its own block, coordinates scaled by 2^(n-1)
--   * colour   -> `\1c&HBBGGRR&` (note the BGR order)
--   * alpha    -> `\1a&HAA&` with AA = 255 - opacity (00 = opaque)
--   * reset    -> `\rDefault` neutralises the `OSD` style mpv applies
-- mpv assigns Layer=0 and monotonically increasing ReadOrder to these lines.
-- Shapes and non-empty text rows each emit an event; neither field is a public Canvas parameter.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local canvas = require 'src.painting.canvas'
local path_mod = require 'src.painting.path'
local color_mod = require 'src.foundation.color'
local paint_mod = require 'src.painting.paint'
local anchor_mod = require 'src.foundation.anchor'
local text_paint_mod = require 'src.painting.text_paint'
local text_style = require 'src.text.text_style'
local transform_mod = require 'src.foundation.transform'
local geometry_mod = require 'src.foundation.geometry'
local ass_text_mod = require 'src.backends.ass_text'

local string = string
local table = table
local tostring = tostring
local type = type

local Canvas = canvas.Canvas
local Path = path_mod.Path
local Verb = path_mod.Verb
local Color = color_mod.Color
local Paint = paint_mod.Paint
local Anchor = anchor_mod.Anchor
local Align = text_style.Align
local Matrix2D = transform_mod.Matrix2D
local Offset = geometry_mod.Offset
local raise = std.raise
local math = math
local floor = math.floor
local min = math.min
local max = math.max
local sqrt = math.sqrt
local format = string.format
local concat = table.concat
local ipairs = ipairs
local pairs = pairs

local ASS_ANCHORS = {
    [Anchor.TOP_LEFT] = 7,
    [Anchor.TOP_CENTER] = 8,
    [Anchor.TOP_RIGHT] = 9,
    [Anchor.CENTER_LEFT] = 4,
    [Anchor.CENTER] = 5,
    [Anchor.CENTER_RIGHT] = 6,
    [Anchor.BOTTOM_LEFT] = 1,
    [Anchor.BOTTOM_CENTER] = 2,
    [Anchor.BOTTOM_RIGHT] = 3
}

local ASS_TEXT_ALIGN_ANCHORS = { [Align.LEFT] = 4, [Align.CENTER] = 5, [Align.RIGHT] = 6 }
---@type table<string, function>
local retained_methods = {}

---@class mod.src.backends.ass_canvas
local M = {}

---@param channel number 0..1
---@return number 0..255
local function to_byte(channel)
    return floor(channel * 255 + 0.5)
end

--- ASS `&HBBGGRR&` digits for a colour.
---@param color_ Color
---@return string
function M.ass_rgb(color_)
    return format('%02X%02X%02X', to_byte(color_.b), to_byte(color_.g), to_byte(color_.r))
end

--- ASS `&HAA&` digits for a colour's alpha (00 = opaque, FF = transparent).
---@param color_ Color
---@return string
function M.ass_alpha(color_)
    return format('%02X', 255 - to_byte(color_.a))
end

---@param value number
---@return string
local function ris(value)
    return format('%d', floor(value + 0.5))
end

---@param value number
---@return int
local function ri(value)
    return floor(value + 0.5)
end

---@param value number
---@return number
local function validate_opacity(value)
    if type(value) ~= 'number' or value ~= value or value == math.huge or value == -math.huge or value < 0 or value > 1 then
        raise(std.ValueError('AssCanvas.opacity must be between 0 and 1'))
    end
    return value
end

---@param color_  Color
---@param opacity number
---@return string
local function ass_alpha_with_opacity(color_, opacity)
    return format('%02X', 255 - to_byte(color_.a * opacity))
end

---@param paint      Paint
---@param force_fill boolean?
---@param opacity    number
---@return string
local function paint_tags(paint, force_fill, opacity)
    local rgb = M.ass_rgb(paint.color)
    local alpha = ass_alpha_with_opacity(paint.color, opacity)
    local blur = paint.blur_radius or 0
    if paint.style == 'stroke' and not force_fill then
        return format(
            '\\blur%g\\bord%g\\shad0\\3c&H%s&\\3a&H%s&\\1c&H%s&\\1a&HFF&', blur, paint.stroke_width, rgb, alpha, rgb
        )
    end
    return format('\\blur%g\\bord0\\shad0\\1c&H%s&\\1a&H%s&', blur, rgb, alpha)
end

---@class AssCanvas: Canvas
---@field events              string[]                                      one ASS `Text` event per shape or non-empty paragraph row
---@field subpixel            integer                                       `\p` level (4 = 8x sub-pixel, the assdraw default)
---@field default_font_family string?                                       resolved by the owning host
---@field private _matrix     Matrix2D
---@field private _clip       Rect?
---@field private _opacity    number
---@field private _stack      { [1]: Matrix2D, [2]: Rect?, [3]: number } []
---@overload fun(subpixel: integer?): self
local AssCanvas = std.class.new('AssCanvas', Canvas)

---@param subpixel integer?
function AssCanvas:__init(subpixel)
    self.events = {}
    self.subpixel = subpixel or 4
    self._stack = {}
    self._matrix = Matrix2D.identity()
    self._clip = nil
    self._opacity = 1
    self.default_font_family = nil
end

--- Drop everything produced so far (start of a frame).
function AssCanvas:reset()
    self.events = {}
    self._stack = {}
    self._matrix = Matrix2D.identity()
    self._clip = nil
    self._opacity = 1
end

--- Private exact-state key; retained render code never reads ASS tags.
---@return table?
function AssCanvas:_retained_state()
    if self.__class ~= AssCanvas then
        return nil
    end
    for name, callback in pairs(retained_methods) do
        if self[name] ~= callback then
            return nil
        end
    end
    return {
        self._matrix.a,
        self._matrix.b,
        self._matrix.c,
        self._matrix.d,
        self._matrix.tx,
        self._matrix.ty,
        self._opacity,
        self.subpixel,
        font = self.default_font_family,
        clip = self._clip
    }
end

---@return string the `ass-events` payload (one line per event)
function AssCanvas:text()
    return concat(self.events, '\n')
end

---@param text string
function AssCanvas:_push(text)
    if type(text) ~= 'string' or text == '' or text:find('[\r\n%z]') then
        raise(std.ValueError('ASS events must be single non-empty lines without NUL'))
    end
    self.events[#self.events + 1] = text
end

---@param x number
---@param y number
---@return number
---@return number
function AssCanvas:_apply(x, y)
    local matrix = self._matrix
    return matrix.a * x + matrix.c * y + matrix.tx, matrix.b * x + matrix.d * y + matrix.ty
end

-- == state ================================================================

function AssCanvas:save()
    local stack = self._stack
    stack[#stack + 1] = { self._matrix, self._clip, self._opacity }
end

function AssCanvas:restore()
    local frame = table.remove(self._stack)
    if frame then
        self._matrix, self._clip, self._opacity = frame[1], frame[2], frame[3]
    end
end

---@param opacity number
function AssCanvas:opacity(opacity)
    self._opacity = self._opacity * validate_opacity(opacity)
end

---@param name  string
---@param value any
---@return number
local function check_finite(name, value)
    if type(value) ~= 'number' or value ~= value or value == math.huge or value == -math.huge then
        raise(std.ValueError('AssCanvas.' .. name .. ' must be a finite number'))
    end
    return value
end

---@param dx number
---@param dy number
function AssCanvas:translate(dx, dy)
    dx, dy = check_finite('translate.x', dx), check_finite('translate.y', dy)
    self._matrix = self._matrix:multiply(Matrix2D.translation(dx, dy))
end

---@param sx number
---@param sy number?
function AssCanvas:scale(sx, sy)
    sy = sy == nil and sx or sy
    sx, sy = check_finite('scale.x', sx), check_finite('scale.y', sy)
    if sx <= 0 or sy <= 0 then
        raise(std.ValueError('AssCanvas only supports positive axis scales'))
    end
    self._matrix = self._matrix:multiply(Matrix2D.scale(sx, sy))
end

---@param rect Rect
function AssCanvas:clip_rect(rect)
    local x0, y0 = self:_apply(rect.left, rect.top)
    local x1, y1 = self:_apply(rect.right, rect.bottom)
    local next_clip = { left = min(x0, x1), top = min(y0, y1), right = max(x0, x1), bottom = max(y0, y1) }
    local previous = self._clip
    if previous then
        next_clip.left = max(next_clip.left, previous.left)
        next_clip.top = max(next_clip.top, previous.top)
        next_clip.right = min(next_clip.right, previous.right)
        next_clip.bottom = min(next_clip.bottom, previous.bottom)
    end
    self._clip = next_clip
end

---@return string
function AssCanvas:_clip_tag()
    local clip = self._clip
    if not clip then
        return ''
    end
    return format('\\clip(%s,%s,%s,%s)', ris(clip.left), ris(clip.top), ris(clip.right), ris(clip.bottom))
end

-- == primitives ===========================================================

---@param path       Path
---@param paint      Paint?
---@param force_fill boolean?
function AssCanvas:_emit_path(path, paint, force_fill)
    local verbs = path:verbs()
    if #verbs == 0 then
        return
    end
    paint = paint or Paint(Color.argb(0xFF000000))

    local k = 2 ^ (self.subpixel - 1)
    local matrix = self._matrix
    local scale_x, scale_y = matrix.a, matrix.d
    local translate_x, translate_y = matrix.tx, matrix.ty
    ---@param x number
    ---@return string
    local function ax(x)
        return ris((scale_x * x + translate_x) * k)
    end
    ---@param y number
    ---@return string
    local function ay(y)
        return ris((scale_y * y + translate_y) * k)
    end

    local parts = {}
    local cx, cy = 0, 0
    for _, verb in ipairs(verbs) do
        local op = verb[1]
        if op == Verb.MOVE_TO then
            cx, cy = verb[2], verb[3]
            parts[#parts + 1] = 'm ' .. ax(cx) .. ' ' .. ay(cy)
        elseif op == Verb.LINE_TO then
            cx, cy = verb[2], verb[3]
            parts[#parts + 1] = 'l ' .. ax(cx) .. ' ' .. ay(cy)
        elseif op == Verb.QUAD_TO then
            local qx, qy, ex, ey = verb[2], verb[3], verb[4], verb[5]
            local c1x, c1y = cx + 2 / 3 * (qx - cx), cy + 2 / 3 * (qy - cy)
            local c2x, c2y = ex + 2 / 3 * (qx - ex), ey + 2 / 3 * (qy - ey)
            parts[#parts + 1] = format('b %s %s %s %s %s %s', ax(c1x), ay(c1y), ax(c2x), ay(c2y), ax(ex), ay(ey))
            cx, cy = ex, ey
        elseif op == Verb.CUBIC_TO then
            parts[#parts + 1] = format(
                'b %s %s %s %s %s %s', ax(verb[2]), ay(verb[3]), ax(verb[4]), ay(verb[5]), ax(verb[6]), ay(verb[7])
            )
            cx, cy = verb[6], verb[7]
        elseif op == Verb.CLOSE then
            parts[#parts + 1] = 'c'
        end
    end

    self:_push(
        format(
            '{\\pos(0,0)\\rDefault\\an7%s%s}{\\p%d}%s{\\p0}', paint_tags(paint, force_fill, self._opacity),
            self:_clip_tag(), self.subpixel, concat(parts, ' ')
        )
    )
end

---@param rect  Rect
---@param paint Paint?
function AssCanvas:draw_rect(rect, paint)
    if self._emit_path ~= AssCanvas._emit_path or self.__class ~= AssCanvas then
        self:_emit_path(Path():add_rect(rect), paint)
        return
    end
    local k = 2 ^ (self.subpixel - 1)
    local matrix = self._matrix
    local left = ri((matrix.a * rect.left + matrix.tx) * k)
    local right = ri((matrix.a * rect.right + matrix.tx) * k)
    local top = ri((matrix.d * rect.top + matrix.ty) * k)
    local bottom = ri((matrix.d * rect.bottom + matrix.ty) * k)
    self:_emit_geometry(
        format('m %d %d l %d %d l %d %d l %d %d c', left, top, right, top, right, bottom, left, bottom), paint
    )
end

---@param data  string
---@param paint Paint?
function AssCanvas:_emit_geometry(data, paint)
    paint = paint or Paint(Color.argb(0xFF000000))
    self:_push(
        format(
            '{\\pos(0,0)\\rDefault\\an7%s%s}{\\p%d}%s{\\p0}', paint_tags(paint, nil, self._opacity), self:_clip_tag(),
            self.subpixel, data
        )
    )
end

---@param rect   Rect
---@param radius number
---@param paint  Paint?
function AssCanvas:draw_rrect(rect, radius, paint)
    if self._emit_path ~= AssCanvas._emit_path or self.__class ~= AssCanvas then
        self:_emit_path(Path():add_rrect(rect, radius), paint)
        return
    end
    local l, t, r, b = rect.left, rect.top, rect.right, rect.bottom
    local rad = min(radius or 0, min(r - l, b - t) / 2)
    if rad <= 0 then
        self:draw_rect(rect, paint)
        return
    end
    local c = rad * 0.5522847498307936
    local k = 2 ^ (self.subpixel - 1)
    local matrix = self._matrix
    local sx, sy, tx, ty = matrix.a, matrix.d, matrix.tx, matrix.ty
    ---@param value number
    ---@return integer
    local function x(value)
        return ri((sx * value + tx) * k)
    end
    ---@param value number
    ---@return integer
    local function y(value)
        return ri((sy * value + ty) * k)
    end
    local data = format(
        'm %d %d l %d %d b %d %d %d %d %d %d l %d %d b %d %d %d %d %d %d l %d %d b %d %d %d %d %d %d l %d %d b %d %d %d %d %d %d c',
        x(l + rad), y(t), x(r - rad), y(t), x(r - rad + c), y(t), x(r), y(t + rad - c), x(r), y(t + rad), x(r),
        y(b - rad), x(r), y(b - rad + c), x(r - rad + c), y(b), x(r - rad), y(b), x(l + rad), y(b), x(l + rad - c), y(b),
        x(l), y(b - rad + c), x(l), y(b - rad), x(l), y(t + rad), x(l), y(t + rad - c), x(l + rad - c), y(t), x(l + rad),
        y(t)
    )
    self:_emit_geometry(data, paint)
end

---@param path  Path
---@param paint Paint?
function AssCanvas:draw_path(path, paint)
    self:_emit_path(path, paint)
end

---@param from  Offset
---@param to    Offset
---@param paint Paint
function AssCanvas:draw_line(from, to, paint)
    paint = paint or Paint(Color.argb(0xFF000000))
    local dx, dy = to.x - from.x, to.y - from.y
    local len = sqrt(dx * dx + dy * dy)
    if len == 0 then
        return
    end
    local half = (paint.stroke_width or 1) / 2
    local nx, ny = -dy / len * half, dx / len * half
    local quad = Path()
        :move_to(from.x + nx, from.y + ny)
        :line_to(to.x + nx, to.y + ny)
        :line_to(to.x - nx, to.y - ny)
        :line_to(from.x - nx, from.y - ny)
        :close()
    self:_emit_path(quad, paint, true)
end

-- == content ==============================================================

---@param line       string
---@param style      TextStyle
---@param position   Offset
---@param text_paint TextPaint?
function AssCanvas:_draw_text_line(line, style, position, text_paint)
    if style.font_size == 0 or line == '' then
        return
    end
    text_paint = text_paint_mod.resolve(text_paint)
    local visual_offset = text_paint.offset
    local x, y = self:_apply(position.x + visual_offset.x, position.y + visual_offset.y)
    local anchor = text_paint.anchor
    if not text_paint._anchor_explicit then
        anchor = style.align == Align.CENTER and Anchor.CENTER or style.align == Align.RIGHT and Anchor.CENTER_RIGHT
            or Anchor.CENTER_LEFT
    end
    local ass_anchor = ASS_ANCHORS[anchor]
    if not text_paint._anchor_explicit then
        ass_anchor = ASS_TEXT_ALIGN_ANCHORS[style.align]
    end
    if not ass_anchor then
        raise(std.ValueError('unsupported ASS text anchor: ' .. tostring(text_paint.anchor)))
    end
    local tags = {
        format('{\\pos(%d,%d)\\rDefault\\an%d\\blur%g', ri(x), ri(y), ass_anchor, style.blur_radius),
        ass_text_mod.shape_tags(style, self.default_font_family)
    }
    tags[#tags + 1] = '\\1c&H' .. M.ass_rgb(style.color) .. '&'
    tags[#tags + 1] = '\\1a&H' .. ass_alpha_with_opacity(style.color, self._opacity) .. '&'
    tags[#tags + 1] = format('\\bord%g', style.outline_width)
    if style.outline_color then
        tags[#tags + 1] = '\\3c&H' .. M.ass_rgb(style.outline_color) .. '&'
        tags[#tags + 1] = '\\3a&H' .. ass_alpha_with_opacity(style.outline_color, self._opacity) .. '&'
    end
    if style.shadow_color then
        tags[#tags + 1] = '\\4c&H' .. M.ass_rgb(style.shadow_color) .. '&'
        tags[#tags + 1] = '\\4a&H' .. ass_alpha_with_opacity(style.shadow_color, self._opacity) .. '&'
        local shadow = style.shadow_offset
        if shadow then
            tags[#tags + 1] = format('\\xshad%g\\yshad%g', shadow.x, shadow.y)
        else
            tags[#tags + 1] = '\\shad0'
        end
        if style.shadow_radius > 0 then
            tags[#tags + 1] = format('\\be%g', style.shadow_radius)
        end
    else
        tags[#tags + 1] = '\\shad0'
    end
    -- A scaled canvas (e.g. inside a FittedBox) scales glyphs with
    -- `\fscx`/`\fscy`; drawings are already scaled by `_apply`.
    if self._matrix.a ~= 1 or self._matrix.d ~= 1 then
        tags[#tags + 1] = format('\\fscx%s\\fscy%s', ris(self._matrix.a * 100), ris(self._matrix.d * 100))
    end
    tags[#tags + 1] = self:_clip_tag()
    tags[#tags + 1] = '}'

    self:_push(concat(tags) .. ass_text_mod.escape_line(line))
end

---@param paragraph  Paragraph
---@param position   Offset
---@param text_paint TextPaint?
function AssCanvas:draw_text(paragraph, position, text_paint)
    if paragraph.style.font_size == 0 or paragraph:is_empty() then
        return
    end
    text_paint = text_paint_mod.resolve(text_paint)
    if #paragraph.lines == 1 then
        self:_draw_text_line(paragraph.lines[1], paragraph.style, position, text_paint)
        return
    end
    local anchor = text_paint.anchor
    if not text_paint._anchor_explicit then
        anchor = paragraph.style.align == Align.CENTER and Anchor.CENTER or paragraph.style.align == Align.RIGHT
                and Anchor.CENTER_RIGHT or Anchor.CENTER_LEFT
    end
    local fraction = anchor_mod.fraction(anchor)
    local middle_anchor = fraction.x == 0 and Anchor.CENTER_LEFT or fraction.x == 1 and Anchor.CENTER_RIGHT
        or Anchor.CENTER
    local line_paint = text_paint:copy_with({ anchor = middle_anchor })
    local top = position.y - paragraph.size.height * fraction.y
    for index, line in ipairs(paragraph.lines) do
        local y = top + (index - 0.5) * paragraph.line_height
        self:_draw_text_line(line, paragraph.style, Offset(position.x, y), line_paint)
    end
end

for _, name in ipairs({
    'draw_rect',
    'draw_rrect',
    'draw_path',
    'draw_line',
    'draw_text',
    '_emit_path',
    '_emit_geometry',
    '_draw_text_line',
    '_apply',
    '_clip_tag',
    '_push',
    'save',
    'restore',
    'translate',
    'scale',
    'clip_rect',
    'opacity'
}) do
    retained_methods[name] = AssCanvas[name]
end

M.AssCanvas = AssCanvas

return M
