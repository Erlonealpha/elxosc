-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Text styling (Flutter's `TextStyle`), backend agnostic.
--
-- A style carries only intent -- size, colour, weight, alignment, wrapping.
-- It never encodes a font file or an ASS override tag; backends translate it.

---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'
local color_mod = require 'src.foundation.color'
local geometry = require 'src.foundation.geometry'

local math = math
local pairs = pairs
local rawequal = rawequal
local string = string
local tostring = tostring
local type = type

local Color = color_mod.Color
local Offset = geometry.Offset
local raise = std.raise

---@class mod.src.text.text_style
local M = {}

---@alias TextAlign
--- | 'left'
--- | 'center'
--- | 'right'

---@alias TextOverflow 'visible' | 'clip' | 'ellipsis'

M.Align = { LEFT = 'left', CENTER = 'center', RIGHT = 'right' }

--- Opaque backend extension data, immutable by convention and compared by identity.
--- The built-in ASS backend does not currently consume these extensions.
---@class TextStyleExtra: table<string, any>
---@field type string

---@class _TextStyleOptions
---@field font_size      number?         non-negative finite logical pixels; default 16
---@field bold           boolean?        default false
---@field color          Color?          default 0xFFFFFFFF
---@field font_family    string?
---@field italic         boolean?        default false
---@field letter_spacing number?         finite extra px between glyphs; default 0
---@field line_height    number?         non-negative finite multiple of font_size; default 1.2
---@field align          TextAlign?      default 'left'
---@field wrap           boolean?        default true
---@field max_lines      integer?        positive visible-line limit; nil means unlimited
---@field overflow       TextOverflow?   default visible
---@field blur_radius    number?         non-negative backend blur intent; default 0
---@field outline_width  number?         non-negative outline width; default 0
---@field outline_color  Color?          outline color intent
---@field shadow_color   Color?          shadow color intent
---@field shadow_offset  Offset?         finite visual shadow offset
---@field shadow_radius  number?         non-negative shadow blur intent; default 0
---@field extra          TextStyleExtra? immutable extension data for a supporting backend

---@type table<string, boolean>
local option_names = {
    font_size = true,
    color = true,
    font_family = true,
    bold = true,
    italic = true,
    letter_spacing = true,
    line_height = true,
    align = true,
    wrap = true,
    max_lines = true,
    overflow = true,
    blur_radius = true,
    outline_width = true,
    outline_color = true,
    shadow_color = true,
    shadow_offset = true,
    shadow_radius = true,
    extra = true
}

---@param options _TextStyleOptions?
---@return _TextStyleOptions
local function check_options(options)
    if options == nil then
        return {}
    end
    if type(options) ~= 'table' then
        raise(std.TypeError('TextStyle expects an options table'))
    end
    for name in pairs(options) do
        if not option_names[name] then
            raise(std.ValueError('unsupported TextStyle option: ' .. tostring(name)))
        end
    end
    return options
end

---@generic T
---@param value   T?
---@param default T
---@return T
local function pick(value, default)
    if value == nil then
        return default
    end
    return value
end

---@param name  string
---@param value number?
---@return number
local function check_finite(name, value)
    if type(value) ~= 'number' or value ~= value or value == math.huge or value == -math.huge then
        raise(std.ValueError('TextStyle.' .. name .. ' must be a finite number'))
    end
    return value
end

---@param name  string
---@param value boolean?
---@return boolean
local function check_boolean(name, value)
    if type(value) ~= 'boolean' then
        raise(std.TypeError('TextStyle.' .. name .. ' must be a boolean'))
    end
    return value
end

---@class TextStyle: std.object
---@field font_size      number
---@field color          Color
---@field font_family    string?
---@field bold           boolean
---@field italic         boolean
---@field letter_spacing number
---@field line_height    number          multiple of `font_size`
---@field align          TextAlign
---@field wrap           boolean
---@field max_lines      integer?
---@field overflow       TextOverflow
---@field blur_radius    number
---@field outline_width  number
---@field outline_color  Color?
---@field shadow_color   Color?
---@field shadow_offset  Offset?
---@field shadow_radius  number
---@field extra          TextStyleExtra?
---@overload fun(options: _TextStyleOptions?): self
local TextStyle = std.class.new('TextStyle')

---@param options _TextStyleOptions?
function TextStyle:__init(options)
    options = check_options(options)
    self.font_size = check_finite('font_size', pick(options.font_size, 16))
    self.color = options.color
    if self.color == nil then
        self.color = Color.argb(0xFFFFFFFF)
    end
    self.font_family = options.font_family
    self.bold = check_boolean('bold', pick(options.bold, false))
    self.italic = check_boolean('italic', pick(options.italic, false))
    self.letter_spacing = check_finite('letter_spacing', pick(options.letter_spacing, 0))
    self.line_height = check_finite('line_height', pick(options.line_height, 1.2))
    self.align = pick(options.align, M.Align.LEFT)
    self.wrap = check_boolean('wrap', pick(options.wrap, true))
    self.max_lines = options.max_lines
    self.overflow = pick(options.overflow, 'visible')
    if self.max_lines ~= nil
        and (type(self.max_lines) ~= 'number' or self.max_lines < 1
            or self.max_lines == math.huge or self.max_lines ~= math.floor(self.max_lines)) then
        raise(std.ValueError('TextStyle.max_lines must be a positive integer'))
    end
    if self.overflow ~= 'visible' and self.overflow ~= 'clip' and self.overflow ~= 'ellipsis' then
        raise(std.ValueError('TextStyle.overflow must be visible, clip or ellipsis'))
    end
    self.blur_radius = check_finite('blur_radius', pick(options.blur_radius, 0))
    self.outline_width = check_finite('outline_width', pick(options.outline_width, 0))
    self.outline_color = options.outline_color
    self.shadow_color = options.shadow_color
    self.shadow_offset = options.shadow_offset
    self.shadow_radius = check_finite('shadow_radius', pick(options.shadow_radius, 0))
    self.extra = options.extra

    if self.font_size < 0 or self.line_height < 0
        or self.blur_radius < 0 or self.outline_width < 0
        or self.shadow_radius < 0 then
        raise(std.ValueError('TextStyle size and effect values must be non-negative'))
    end
    check_finite('line_height_px', self:line_height_px())
    if not dataclass.isinstance(self.color, Color) then
        raise(std.TypeError('TextStyle.color must be a Color'))
    end
    if self.font_family ~= nil and type(self.font_family) ~= 'string' then
        raise(std.TypeError('TextStyle.font_family must be a string'))
    end
    if self.outline_color ~= nil and not dataclass.isinstance(self.outline_color, Color) then
        raise(std.TypeError('TextStyle.outline_color must be a Color'))
    end
    if self.shadow_color ~= nil and not dataclass.isinstance(self.shadow_color, Color) then
        raise(std.TypeError('TextStyle.shadow_color must be a Color'))
    end
    if self.shadow_offset ~= nil then
        if not dataclass.isinstance(self.shadow_offset, Offset) then
            raise(std.TypeError('TextStyle.shadow_offset must be an Offset'))
        end
        check_finite('shadow_offset.x', self.shadow_offset.x)
        check_finite('shadow_offset.y', self.shadow_offset.y)
    end
    if self.align ~= M.Align.LEFT and self.align ~= M.Align.CENTER and self.align ~= M.Align.RIGHT then
        raise(std.ValueError('TextStyle.align must be left, center or right'))
    end
    if self.extra ~= nil then
        if type(self.extra) ~= 'table' or type(self.extra.type) ~= 'string' or self.extra.type == '' then
            raise(std.TypeError('TextStyle.extra must be a table with a non-empty string type'))
        end
    end
end

---@return string
function TextStyle:__tostring()
    return string.format('TextStyle(%g, %s)', self.font_size, self.font_family or 'default')
end

---@param other TextStyle
---@return boolean
function TextStyle:__eq(other)
    return not (self.font_size ~= other.font_size or self.color ~= other.color or self.font_family ~= other.font_family
        or self.bold ~= other.bold or self.italic ~= other.italic or self.letter_spacing ~= other.letter_spacing
        or self.line_height ~= other.line_height or self.align ~= other.align or self.wrap ~= other.wrap
        or self.max_lines ~= other.max_lines or self.overflow ~= other.overflow or self.blur_radius ~= other.blur_radius
        or self.outline_width ~= other.outline_width or self.outline_color ~= other.outline_color
        or self.shadow_color ~= other.shadow_color or self.shadow_offset ~= other.shadow_offset
        or self.shadow_radius ~= other.shadow_radius or not rawequal(self.extra, other.extra))
end

---@return number
function TextStyle:line_height_px()
    return self.font_size * self.line_height
end

--- Derive a copy with a subset of fields replaced.
---@param options _TextStyleOptions?
---@return TextStyle
function TextStyle:copy_with(options)
    options = check_options(options)
    return TextStyle({
        font_size = pick(options.font_size, self.font_size),
        color = pick(options.color, self.color),
        font_family = pick(options.font_family, self.font_family),
        bold = pick(options.bold, self.bold),
        italic = pick(options.italic, self.italic),
        letter_spacing = pick(options.letter_spacing, self.letter_spacing),
        line_height = pick(options.line_height, self.line_height),
        align = pick(options.align, self.align),
        wrap = pick(options.wrap, self.wrap),
        max_lines = pick(options.max_lines, self.max_lines),
        overflow = pick(options.overflow, self.overflow),
        blur_radius = pick(options.blur_radius, self.blur_radius),
        outline_width = pick(options.outline_width, self.outline_width),
        outline_color = pick(options.outline_color, self.outline_color),
        shadow_color = pick(options.shadow_color, self.shadow_color),
        shadow_offset = pick(options.shadow_offset, self.shadow_offset),
        shadow_radius = pick(options.shadow_radius, self.shadow_radius),
        extra = pick(options.extra, self.extra)
    })
end

M.TextStyle = TextStyle

return M
