-- mpv-style .conf persistence backend with comment, blank-line, order, and
-- alias preservation on in-place write-back.

---@namespace elxosc
---@using elxosc
---@using elxosc.config
---@using elxosc.host

local std = require 'elxlibs.std'
local backend_mod = require 'config.src.backend'

local io = io
local ipairs = ipairs
local os = os
local pairs = pairs
local string = string
local table = table
local tostring = tostring
local type = type
local format = string.format
local raise = std.raise
local ConfigBackend = backend_mod.ConfigBackend

---@class mod.host.mpv_config_conf
local M = {}

local UTF8_BOM = '\239\187\191'

---@alias host.ConfSectionMode 'flat' | 'top_level'

---@class host._ConfParseOptions
---@field section_mode? ConfSectionMode

---@param section_mode any
---@return ConfSectionMode
local function validate_section_mode(section_mode)
    if section_mode == nil then
        return 'flat'
    end
    if section_mode ~= 'flat' and section_mode ~= 'top_level' then
        raise(std.ValueError(format("unsupported .conf section_mode '%s'", tostring(section_mode))))
    end
    return section_mode
end

---@param trimmed_line string
---@return boolean
local function is_section_header(trimmed_line)
    return trimmed_line:match('^%[.+%]$') ~= nil
end

---@param text string
---@return string
local function trim(text)
    return (text:gsub('^%s+', ''):gsub('%s+$', ''))
end

---@param raw string
---@return string
local function unquote_value(raw)
    local trimmed = trim(raw)
    if #trimmed >= 2 and trimmed:sub(1, 1) == '"' and trimmed:sub(-1) == '"' then
        local inner = trimmed:sub(2, -2)
        local result = {}
        local index = 1
        local length = #inner
        while index <= length do
            local char = inner:sub(index, index)
            if char == '\\' and index < length then
                local next_char = inner:sub(index + 1, index + 1)
                if next_char == 'n' then
                    result[#result + 1] = '\n'
                elseif next_char == 'r' then
                    result[#result + 1] = '\r'
                elseif next_char == 't' then
                    result[#result + 1] = '\t'
                elseif next_char == '"' then
                    result[#result + 1] = '"'
                elseif next_char == '\\' then
                    result[#result + 1] = '\\'
                else
                    result[#result + 1] = '\\' .. next_char
                end
                index = index + 2
            else
                result[#result + 1] = char
                index = index + 1
            end
        end
        return table.concat(result)
    end
    return trimmed
end

---@param value string
---@return string
function M.format_conf_value(value)
    local text = tostring(value)
    local needs_quotes = text:find('[\r\n]') ~= nil or text:match('^%s') ~= nil
        or text:match('%s$') ~= nil or text:sub(1, 1) == '"'
    if not needs_quotes then
        return text
    end
    local escaped = text
        :gsub('\\', '\\\\')
        :gsub('"', '\\"')
        :gsub('\r', '\\r')
        :gsub('\n', '\\n')
    return '"' .. escaped .. '"'
end

---@param content string
---@return string[] lines
---@return string newline
local function split_lines(content)
    local newline = content:find('\r\n', 1, true) ~= nil and '\r\n' or '\n'
    local normalized = content:gsub('\r\n', '\n')
    local lines = {}
    local start_pos = 1
    local length = #normalized
    while start_pos <= length do
        local nl_pos = normalized:find('\n', start_pos, true)
        if nl_pos == nil then
            lines[#lines + 1] = normalized:sub(start_pos)
            break
        end
        lines[#lines + 1] = normalized:sub(start_pos, nl_pos - 1)
        start_pos = nl_pos + 1
    end
    return lines, newline
end

---@param content string
---@param options _ConfParseOptions?
---@return table<string, string> raw_map
---@return ConfigDiagnostic[] diagnostics
function M.parse_conf(content, options)
    if type(content) ~= 'string' then
        raise(std.TypeError('parse_conf expects a string'))
    end
    local section_mode = validate_section_mode(options and options.section_mode or nil)
    if content:sub(1, 3) == UTF8_BOM then
        content = content:sub(4)
    end
    local lines = split_lines(content)
    local raw_map = {}
    local diagnostics = {}
    for line_index, line in ipairs(lines) do
        local trimmed_line = trim(line)
        if trimmed_line ~= '' and trimmed_line:sub(1, 1) ~= '#' then
            if section_mode == 'top_level' and is_section_header(trimmed_line) then
                break
            end
            local eq_pos = line:find('=', 1, true)
            if eq_pos == nil then
                if section_mode == 'flat' then
                    diagnostics[#diagnostics + 1] = {
                        level = 'warn',
                        code = 'malformed_line',
                        line = line_index,
                        message = format('ignoring malformed .conf line %d (missing "=")', line_index)
                    }
                end
            else
                local key = trim(line:sub(1, eq_pos - 1))
                if key == '' then
                    diagnostics[#diagnostics + 1] = {
                        level = 'warn',
                        code = 'malformed_line',
                        line = line_index,
                        message = format('ignoring malformed .conf line %d (empty key)', line_index)
                    }
                else
                    local raw_val = line:sub(eq_pos + 1)
                    raw_map[key] = unquote_value(raw_val)
                end
            end
        end
    end
    return raw_map, diagnostics
end

---@param original_content string?
---@param payload          ConfigSavePayload
---@param options          _ConfParseOptions?
---@return string
function M.update_conf(original_content, payload, options)
    local section_mode = validate_section_mode(options and options.section_mode or nil)
    local content = original_content or ''
    local has_bom = content:sub(1, 3) == UTF8_BOM
    if has_bom then
        content = content:sub(4)
    end
    local lines, newline = split_lines(content)

    ---@type table<string, { action: 'set' | 'remove', canonical: string, formatted?: string }>
    local key_actions = {}
    local pending_append = {}
    local dirty_formatted = payload.dirty_formatted or {}
    local removed = payload.removed or {}
    local items = payload.items or {}

    for canonical, raw_formatted in pairs(dirty_formatted) do
        local formatted = M.format_conf_value(raw_formatted)
        local action = { action = 'set', canonical = canonical, formatted = formatted }
        key_actions[canonical] = action
        pending_append[canonical] = formatted
        local item = items[canonical]
        if item ~= nil then
            for _, alias in ipairs(item:get_aliases()) do
                key_actions[alias] = action
            end
        end
    end

    for canonical in pairs(removed) do
        local action = { action = 'remove', canonical = canonical }
        key_actions[canonical] = action
        local item = items[canonical]
        if item ~= nil then
            for _, alias in ipairs(item:get_aliases()) do
                key_actions[alias] = action
            end
        end
    end

    local written_canonical = {}
    local output_lines = {}
    local in_section = false
    local appended = false

    local function flush_pending_append()
        if appended then
            return
        end
        appended = true
        local append_keys = {}
        for canonical in pairs(pending_append) do
            append_keys[#append_keys + 1] = canonical
        end
        table.sort(append_keys)
        for _, canonical in ipairs(append_keys) do
            output_lines[#output_lines + 1] = canonical .. '=' .. pending_append[canonical]
        end
    end

    for _, line in ipairs(lines) do
        if in_section then
            output_lines[#output_lines + 1] = line
        else
            local trimmed_line = trim(line)
            if section_mode == 'top_level' and is_section_header(trimmed_line) then
                local trailing_blanks = {}
                while #output_lines > 0 and trim(output_lines[#output_lines]) == '' do
                    trailing_blanks[#trailing_blanks + 1] = table.remove(output_lines)
                end
                flush_pending_append()
                for index = #trailing_blanks, 1, -1 do
                    output_lines[#output_lines + 1] = trailing_blanks[index]
                end
                output_lines[#output_lines + 1] = line
                in_section = true
            elseif trimmed_line == '' or trimmed_line:sub(1, 1) == '#' then
                output_lines[#output_lines + 1] = line
            else
                local eq_pos = line:find('=', 1, true)
                if eq_pos == nil then
                    output_lines[#output_lines + 1] = line
                else
                    local lhs = line:sub(1, eq_pos - 1)
                    local key = trim(lhs)
                    local action = key_actions[key]
                    if action == nil then
                        output_lines[#output_lines + 1] = line
                    elseif action.action == 'remove' then
                        -- drop removed key line
                    elseif action.action == 'set' then
                        if not written_canonical[action.canonical] then
                            local indent = lhs:match('^(%s*)') or ''
                            output_lines[#output_lines + 1] = indent .. key .. '=' .. action.formatted
                            written_canonical[action.canonical] = true
                            pending_append[action.canonical] = nil
                        end
                    end
                end
            end
        end
    end

    flush_pending_append()

    if #output_lines == 0 then
        return ''
    end
    local rendered = table.concat(output_lines, newline) .. newline
    if has_bom then
        return UTF8_BOM .. rendered
    end
    return rendered
end

---@class host._ConfBackendOptions
---@field path          string
---@field section_mode? ConfSectionMode

---@class host.ConfBackend: ConfigBackend
---@field path         string
---@field section_mode ConfSectionMode
---@overload fun(options: _ConfBackendOptions): self
local ConfBackend = std.class.new('ConfBackend', ConfigBackend)

---@param options _ConfBackendOptions
function ConfBackend:__init(options)
    if type(options) ~= 'table' or type(options.path) ~= 'string' or options.path == '' then
        raise(std.ValueError('ConfBackend expects options.path as a non-empty string'))
    end
    self.path = options.path
    self.section_mode = validate_section_mode(options.section_mode)
end

---@return table<string, string> raw_map
---@return ConfigDiagnostic[] diagnostics
function ConfBackend:load()
    local handle, open_err = io.open(self.path, 'rb')
    if handle == nil then
        return {}, {}
    end
    local content, read_err = handle:read('*a')
    handle:close()
    if content == nil then
        return {}, {
                {
                    level = 'error',
                    code = 'conf_read_failed',
                    message = format("failed to read '%s': %s", self.path, tostring(read_err or open_err))
                }
            }
    end
    return M.parse_conf(content, { section_mode = self.section_mode })
end

---@param payload ConfigSavePayload
---@return boolean ok
---@return string? err
function ConfBackend:save(payload)
    if type(payload) ~= 'table' then
        raise(std.TypeError('ConfBackend:save expects a save payload table'))
    end
    local existing = ''
    local read_handle = io.open(self.path, 'rb')
    if read_handle ~= nil then
        local read_content = read_handle:read('*a')
        read_handle:close()
        if type(read_content) == 'string' then
            existing = read_content
        end
    end

    local rendered = M.update_conf(existing, payload, { section_mode = self.section_mode })
    local tmp_path = self.path .. '.tmp'
    local write_handle, open_err = io.open(tmp_path, 'wb')
    if write_handle == nil then
        return false, format("failed to open temp file '%s': %s", tmp_path, tostring(open_err))
    end
    local write_ok, write_err = write_handle:write(rendered)
    local close_ok, close_err = write_handle:close()
    if not write_ok or not close_ok then
        os.remove(tmp_path)
        return false, format("failed to write temp file '%s': %s", tmp_path, tostring(write_err or close_err))
    end

    local renamed, rename_err = os.rename(tmp_path, self.path)
    if not renamed then
        os.remove(self.path)
        renamed, rename_err = os.rename(tmp_path, self.path)
        if not renamed then
            os.remove(tmp_path)
            return false, format("failed to commit '%s': %s", self.path, tostring(rename_err))
        end
    end
    return true, nil
end

M.ConfBackend = ConfBackend

return M
