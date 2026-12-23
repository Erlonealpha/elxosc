-- Read user-owned language packs once, outside build and paint.
---@namespace elxosc
---@using elxosc
---@using elxosc.host

local mp = require 'mp'
local config_mod = require 'host.mpv_config'
local locale_mod = require 'src.foundation.locale'
local grapheme_mod = require 'src.text.grapheme'

local Locale = locale_mod.Locale
local type = type
local pcall = pcall
local pairs = pairs
local ipairs = ipairs
local table = table
local io = io
local os = os
local max_bytes = 1024 * 1024

---@class mod.host.mpv_locales
local M = {}

---@param store   config.ConfigStore
---@param getenv? fun(name: string): string?
---@return string
function M.detect(store, getenv)
    if store:has('mpvnet.language') then
        local tag = Locale.normalize(
            store:get('mpvnet.language') --[[@as string]]
        )
        if tag then
            return tag
        end
    end
    local lookup = getenv or os.getenv
    for _, name in ipairs({ 'LC_ALL', 'LC_MESSAGES', 'LANG' }) do
        local value = lookup(name)
        if value and value ~= '' then
            local tag = Locale.normalize(value:match('^[^.@]+') or '')
            if tag then
                return tag
            end
            break
        end
    end
    return 'en'
end

---@param path string
---@return string?
local function read_pack(path)
    local file = io.open(path, 'rb')
    if not file then
        return nil
    end
    local data = file:read(max_bytes + 1)
    file:close()
    if data and #data <= max_bytes and not data:find('%z') and pcall(grapheme_mod.validate_utf8, data) then
        return data
    end
    return nil
end

---@class host._LanguagePack
---@field version  integer
---@field locale   string
---@field name     string
---@field messages table<string, table<string, string>>

---@param tag  string
---@param pack host._LanguagePack?
---@return boolean
local function valid_pack(tag, pack)
    return type(pack) == 'table' and pack.version == 1
        and Locale.normalize(pack.locale) == tag and type(pack.name) == 'string'
        and pack.name:find('%S') ~= nil and not pack.name:find('%c')
        and pcall(grapheme_mod.validate_utf8, pack.name) and type(pack.messages) == 'table'
end

--- mp.utils preserves the JSON container type even when there are no entries.
local function is_object(value, utils)
    if type(value) ~= 'table' then
        return false
    end
    if next(value) == nil then
        local ok, json = pcall(utils.format_json, value)
        return ok and json == '{}'
    end
    for key in pairs(value) do
        if type(key) ~= 'string' then
            return false
        end
    end
    return true
end

local function validate_domains(pack, filename, utils)
    if not is_object(pack.messages, utils) then
        return false
    end
    local domains = {}
    for domain, messages in pairs(pack.messages) do
        if domain:find('%S') and not domain:find('%c') and is_object(messages, utils) then
            domains[domain] = messages
        else
            mp.msg.warn('elxosc: invalid message domain ' .. domain .. ' in ' .. filename)
        end
    end
    pack.messages = domains
    return next(domains) ~= nil
end

---@param store config.ConfigStore
---@return player.LanguagePacks
function M.load(store)
    local root = config_mod.resolve_path('~~/elxosc-locales')
    local ok, utils = pcall(require, 'mp.utils')
    ---@type player.LanguagePacks
    local result = { auto = M.detect(store), names = {}, domains = {}, warn = mp.msg.warn }
    if not ok or type(utils.readdir) ~= 'function' or type(utils.parse_json) ~= 'function' then
        return result
    end
    local listed, files = pcall(utils.readdir, root, 'files')
    if not listed or type(files) ~= 'table' then
        return result
    end
    table.sort(files)
    ---@type table<string, host._LanguagePack>
    local packs = {}
    local sources, conflicts = {}, {}
    for _, filename in ipairs(files) do
        local stem = filename:match('^(.+)%.[jJ][sS][oO][nN]$')
        if stem then
            local tag = Locale.normalize(stem)
            local data = tag and read_pack(root .. '/' .. filename)
            local parsed, pack = pcall(utils.parse_json, data or '', false, false)
            if not tag or not data
                or not parsed or not valid_pack(tag, pack)
                or not validate_domains(pack, filename, utils) then
                mp.msg.warn('elxosc: invalid or unreadable language pack ' .. filename)
            elseif sources[tag] then
                conflicts[tag] = true
                mp.msg.warn('elxosc: conflicting language packs ' .. sources[tag] .. ' and ' .. filename)
            else
                sources[tag] = filename
                packs[tag] = pack
            end
        end
    end
    for tag, pack in pairs(packs) do
        if not conflicts[tag] then
            for domain, messages in pairs(pack.messages) do
                local catalog = result.domains[domain] or {}
                catalog[tag] = messages
                result.domains[domain] = catalog
                result.names[tag] = pack.name
            end
        end
    end
    return result
end

return M
