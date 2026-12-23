-- Canonical language, script and region tags for UI resource selection.
---@namespace elxosc
---@using elxosc

local std = require 'elxlibs.std'
local dataclass = require 'elxlibs.dataclass'

local type = type
local table = table
local raise = std.raise

---@class mod.src.foundation.locale
local M = {}

---@param value string
---@return string?
local function normalize(value)
    if type(value) ~= 'string' or #value > 12 then
        return nil
    end
    local parts = {}
    for part in (value .. '-'):gmatch('([^_%-]*)[_%-]') do
        if part == '' then
            return nil
        end
        parts[#parts + 1] = part
    end
    if not parts[1]:match('^[a-zA-Z][a-zA-Z][a-zA-Z]?$') then
        return nil
    end
    parts[1] = parts[1]:lower()
    local index = 2
    if parts[2] and parts[2]:match('^[a-zA-Z][a-zA-Z][a-zA-Z][a-zA-Z]$') then
        parts[2] = parts[2]:sub(1, 1):upper() .. parts[2]:sub(2):lower()
        index = 3
    end
    local region = parts[index]
    if region then
        if not region:match('^[a-zA-Z][a-zA-Z]$') and not region:match('^%d%d%d$') then
            return nil
        end
        parts[index] = region:upper()
    end
    if #parts > index then
        return nil
    end
    return table.concat(parts, '-')
end

---@param value string
---@return string
local function require_tag(value)
    local tag = normalize(value)
    if not tag then
        raise(std.ValueError('invalid locale tag'))
    end
    return tag
end

---@class Locale: dataclass.Object
---@field tag string
---@overload fun(tag: string): self
local Locale = dataclass.new('Locale', nil, { init = true, eq = true, repr = false })({
    dataclass.field('tag', nil, { converter = require_tag })
})

Locale.normalize = normalize

---@return string
function Locale:__tostring()
    return self.tag
end

---@param fallback string?
---@return string[]
function Locale:candidates(fallback)
    local tags = {}
    local seen = {}
    ---@param tag string
    local function add(tag)
        if not seen[tag] then
            tags[#tags + 1] = tag
            seen[tag] = true
        end
    end
    local language = self.tag:match('^[a-z]+') or self.tag
    local script = self.tag:match('^%a+%-(%u%l%l%l)')
    add(self.tag)
    if script then
        add(language .. '-' .. script)
    elseif language == 'zh' then
        local region = self.tag:match('%-(%u%u)$')
        local traditional = region == 'TW' or region == 'HK' or region == 'MO'
        add(traditional and 'zh-Hant' or 'zh-Hans')
    end
    add(language)
    if fallback then
        add(require_tag(fallback))
    end
    add('en')
    return tags
end

dataclass.finish(Locale)
M.Locale = Locale
return M
