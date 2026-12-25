-- Shared ordering for ordinary and grouped append slots. No builder execution.
---@namespace elxosc
---@using elxosc
---@using elxosc.define

local std = require 'elxlibs.std'
local modules = require 'define.src.modules'
local widgets = require 'src.widgets.framework'

---@class mod.define.src.order
local M = {}

---@class define.SlotEntry
---@field id?       string
---@field scope_id? string
---@field name?     string
---@field sequence  integer
---@field priority  number
---@field pos       SlotPosition
---@field group     string
---@field opts      SpecOptions
---@field widget    Widget

---@class define.SlotEntries
---@field count     integer
---@field [integer] SlotEntry

---@class define._OrderedItem: SlotEntry
---@field contribution? Contribution

---@alias define.OrderWarning fun(message: string, contribution?: Contribution)

---@param value any
---@return boolean
local function valid_name(value)
    return type(value) == 'string' and value ~= '' and not value:find('%c')
end

---@param options SlotSpecOptions
---@return string[], string, table<integer, string>
function M.layout(options)
    local groups, seen, anchors = {}, {}, {}
    local names = options.groups or { 'default' }
    if type(names) ~= 'table' then
        std.raise(std.TypeError('expected a group array'))
    end
    for index, name in ipairs(names) do
        if not valid_name(name) or seen[name] then
            std.raise(std.ValueError('expected distinct group names'))
        end
        seen[name] = true
        groups[index] = name
    end
    for index in pairs(names) do
        if type(index) ~= 'number' or not groups[index] then
            std.raise(std.ValueError('expected a dense group array'))
        end
    end
    local default = options.default_group or groups[1]
    if not default or not seen[default] then
        std.raise(std.ValueError('expected a declared default group'))
    end
    local used = {}
    for index, id in pairs(options.anchors or {}) do
        if type(index) ~= 'number' or index < 1
            or index % 1 ~= 0 or not valid_name(id)
            or used[id] or id:match('^ext%.')
            or id:match('^user%.') then
            std.raise(std.ValueError('invalid, reserved or duplicate built-in anchor'))
        end
        anchors[index] = id
        used[id] = true
    end
    return groups, assert(default), anchors
end

---@param items   _OrderedItem[]
---@param pending _OrderedItem[]
---@param known   table<string, string>
---@param warn    OrderWarning
local function insert_group(items, pending, known, warn)
    table.sort(pending, function (a, b)
        if a.priority ~= b.priority then
            return a.priority > b.priority
        end
        return a.sequence < b.sequence
    end)
    local indices = {}
    local function reindex(start)
        for index = start, #items do
            local id = items[index].id
            if id then
                indices[id] = index
            end
        end
    end
    reindex(1)
    while #pending > 0 do
        local waiting = {}
        for _, item in ipairs(pending) do
            local position, index = item.pos, nil
            if position == 'first' then
                index = 1
            elseif position == 'last' then
                index = #items + 1
            elseif type(position) == 'table' and (position.before ~= nil) ~= (position.after ~= nil) then
                local anchor = position.before or position.after
                if not known[anchor] then
                    warn('unresolved append anchor: ' .. tostring(anchor), item.contribution)
                elseif known[anchor] ~= item.group then
                    warn('cross-group append anchor: ' .. anchor, item.contribution)
                elseif not indices[anchor] then
                    waiting[#waiting + 1] = item
                else
                    index = indices[anchor] + (position.before and 0 or 1)
                end
            else
                warn('expected first, last, before or after', item.contribution)
            end
            if index then
                table.insert(items, index, item)
                reindex(index)
            end
        end
        if #waiting == #pending then
            for _, item in ipairs(waiting) do
                warn('cyclic or unresolved append positions', item.contribution)
            end
            break
        end
        pending = waiting
    end
end

---@param spec     SlotSpec
---@param defaults Widget | Widget[] | nil
---@param entries  _CompositionAssemblerContribution[]
---@param warn     OrderWarning
---@return _OrderedItem[]
function M.sort(spec, defaults, entries, warn)
    local items, pending, known = {}, {}, {}
    for _, group in ipairs(spec.groups) do
        items[group], pending[group] = {}, {}
    end
    if defaults and (type(defaults) ~= 'table' or std.isinstance(defaults, widgets.Widget)) then
        warn('append default must be a Widget array')
        defaults = nil
    end
    local base = items[spec.default_group]
    for index, widget in ipairs(defaults or {}) do
        if std.isinstance(widget, widgets.Widget) then
            local id = spec.anchors[index]
            if id then
                known[id] = spec.default_group
            end
            base[#base + 1] = {
                id = id,
                widget = widget,
                sequence = 0,
                priority = 0,
                pos = 'last',
                group = spec.default_group,
                opts = {}
            }
        else
            warn('non-Widget default entry')
        end
    end
    for _, entry in ipairs(entries) do
        local opts, source = entry.opts, entry.contribution
        local group = opts.group or spec.default_group
        local name = entry.local_name
        local id = name and modules.qualify(source.scope_id, name)
        if not pending[group] then
            warn('unknown append group: ' .. tostring(group), source)
        elseif id and known[id] then
            warn('duplicate append identity: ' .. id, source)
        else
            if id then
                known[id] = group
            end
            local bucket = pending[group]
            bucket[#bucket + 1] = {
                id = id,
                name = name,
                scope_id = source.scope_id,
                sequence = source.sequence,
                priority = opts.priority or 0,
                pos = opts.pos or 'last',
                group = group,
                opts = opts,
                widget = entry.widget,
                contribution = source
            }
        end
    end
    local result = {}
    for _, group in ipairs(spec.groups) do
        insert_group(items[group], pending[group], known, warn)
        for _, item in ipairs(items[group]) do
            if spec.append_limit and #result >= spec.append_limit then
                warn('append contribution exceeds SlotSpec.append_limit', item.contribution)
            else
                result[#result + 1] = item
            end
        end
    end
    return result
end

local function reject_write()
    std.raise(std.RuntimeError('Slot entries are read-only'))
end

--- LuaJIT 5.1 table proxies expose a count instead of relying on __len.
---@param items _OrderedItem[]
---@param copy  fun(value: any): any
---@return SlotEntries
function M.view(items, copy)
    local entries = { count = #items }
    for index, item in ipairs(items) do
        entries[index] = setmetatable({}, {
            __index = function (_, key)
                if key ~= 'contribution' then
                    return copy(item[key])
                end
            end,
            __newindex = reject_write,
            __metatable = false
        })
    end
    return setmetatable({}, { __index = entries, __newindex = reject_write, __metatable = false })
end

return M
