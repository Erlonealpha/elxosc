-- Compile ordered shell declarations once, without capturing a mounted context.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local raise = std.raise
local ipairs = ipairs
local pairs = pairs
local type = type
local huge = math.huge

---@class mod.player.src.shell
local M = {}

---@class player.ShellRow
---@field items  string[]
---@field gap    number
---@field inline boolean

---@class player.ShellGroups
---@field window string[]
---@field left   string[]
---@field pairs  string[]
---@field right  string[]

---@class player.ShellSpec
---@field rows            ShellRow[]
---@field groups          ShellGroups
---@field inset           number
---@field controls_bottom number
---@field floors          table<string, number>
---@field pair_discount   number
---@field heights         table<string, number>
---@field time_width      number
---@field track_margin    number
---@field companion_width number
---@field column_gap      number
---@field track_row       integer

---@class player.ShellBuilder
---@field spec ShellSpec
---@overload fun(): self
local ShellBuilder = std.class.new('ShellBuilder')

local positions = {
    window = { minimize = true, fullscreen = true, close = true },
    left = { audio = true, subtitle = true, volume = true, volume_slider = true, left_controls = true },
    pairs = { jump = true, chapter = true, playlist = true },
    right = {
        fullscreen = true,
        loop = true,
        ontop = true,
        settings = true,
        right_controls = true,
        info = true,
        screenshot = true,
        download = true
    },
    body = { title = true, description = true, time_left = true, time_right = true, chapter = true, seekbar = true }
}

---@param name  string
---@param value number
---@return number
local function dimension(name, value)
    if type(value) ~= 'number' or value ~= value or value < 0 or value == huge then
        raise(std.ValueError('Shell.' .. name .. ' must be finite and non-negative'))
    end
    return value
end

---@param area  string
---@param items string[]
---@param seen  table<string, boolean>
---@return string[]
local function copy_items(area, items, seen)
    local result = {}
    local valid = positions[area]
    if not valid or type(items) ~= 'table' then
        raise(std.ValueError('Shell: invalid group ' .. tostring(area)))
    end
    for i, name in ipairs(items) do
        if not valid[name] or seen[name] then
            raise(std.ValueError('Shell.' .. area .. ': unknown or duplicate position ' .. tostring(name)))
        end
        seen[name] = true
        result[i] = name
    end
    for k in pairs(items) do
        if result[k] == nil then
            raise(std.ValueError('Shell.' .. area .. ': dense list expected'))
        end
    end
    return result
end

function ShellBuilder:__init()
    self.spec = {
        rows = {},
        groups = { window = {}, left = {}, pairs = {}, right = {} },
        inset = 25,
        controls_bottom = 40,
        floors = {},
        pair_discount = 0,
        heights = { title = 35, description = 19, chapter = 19, time_left = 20, time_right = 20 },
        time_width = 90,
        track_margin = 75,
        companion_width = 120,
        column_gap = 12,
        track_row = 0
    }
end

-- Optional disclosure thresholds. Physical fit is checked separately.
---@param floors        table<string, number>
---@param pair_discount number?
---@return self
function ShellBuilder:thresholds(floors, pair_discount)
    local limits = {}
    for name, width in pairs(floors) do
        if not positions.left[name] and not positions.right[name] then
            raise(std.ValueError('Shell.thresholds: unknown side position ' .. tostring(name)))
        end
        limits[name] = dimension(name, width)
    end
    if pair_discount == nil then
        pair_discount = 0
    end
    self.spec.pair_discount = dimension('pair_discount', pair_discount)
    self.spec.floors = limits
    return self
end

---@param inset           number
---@param controls_bottom number
---@param column_gap      number?
---@return self
function ShellBuilder:spacing(inset, controls_bottom, column_gap)
    self.spec.inset = dimension('inset', inset)
    self.spec.controls_bottom = dimension('controls_bottom', controls_bottom)
    if column_gap ~= nil then
        self.spec.column_gap = dimension('column_gap', column_gap)
    end
    return self
end

---@param name  string
---@param items string[]
---@return self
function ShellBuilder:group(name, items)
    if name == 'body' then
        raise(std.ValueError('Shell.body expects rows'))
    end
    self.spec.groups[name] = copy_items(name, items, {})
    return self
end

-- Rows grow from the transport towards the top. Gaps are measured between
-- bands, not between the larger pointer targets extending beyond them.
---@param items  string[]
---@param gap    number
---@param inline boolean?
---@return self
function ShellBuilder:row(items, gap, inline)
    local rows = self.spec.rows
    local names = copy_items('body', items, {})
    if #names == 0 or (inline ~= nil and type(inline) ~= 'boolean') then
        raise(std.ValueError('Shell.body: invalid row'))
    end
    rows[#rows + 1] = { items = names, gap = dimension('gap', gap), inline = inline == true }
    return self
end

---@param source ShellSpec
---@return ShellSpec
local function snapshot(source)
    local groups = source.groups
    local spec = {
        inset = dimension('inset', source.inset),
        controls_bottom = dimension('controls_bottom', source.controls_bottom),
        pair_discount = dimension('pair_discount', source.pair_discount),
        time_width = dimension('time_width', source.time_width),
        track_margin = dimension('track_margin', source.track_margin),
        companion_width = dimension('companion_width', source.companion_width),
        column_gap = dimension('column_gap', source.column_gap),
        heights = {},
        floors = {},
        track_row = 0,
        rows = {},
        groups = {
            window = copy_items('window', groups.window, {}),
            pairs = copy_items('pairs', groups.pairs, {}),
            left = copy_items('left', groups.left, {}),
            right = copy_items('right', groups.right, {})
        }
    }
    for name, height in pairs(source.heights) do
        spec.heights[name] = dimension(name, height)
    end
    for name, width in pairs(source.floors) do
        spec.floors[name] = dimension(name, width)
    end
    local seen = {}
    for i, row in ipairs(source.rows) do
        local names = copy_items('body', row.items, seen)
        local track = false
        local has_time = false
        for _, name in ipairs(names) do
            if name == 'seekbar' then
                track = true
                spec.track_row = i
            elseif name == 'time_left' or name == 'time_right' then
                has_time = true
            end
            if row.inline and name ~= 'time_left' and name ~= 'chapter' and name ~= 'time_right' then
                raise(std.ValueError('Shell.body: invalid inline position ' .. name))
            end
        end
        if track and #names > 1 and (#names ~= 3 or names[1] ~= 'time_left' or names[3] ~= 'time_right') then
            raise(std.ValueError('Shell.body: seekbar requires a band or two time labels'))
        end
        if has_time and not track and not row.inline then
            raise(std.ValueError('Shell.body: time labels must share an inline row or flank the seekbar'))
        end
        if row.inline and (names[1] ~= 'time_left' or names[#names] ~= 'time_right') then
            raise(std.ValueError('Shell.body: inline row requires both time labels'))
        end
        spec.rows[i] = { items = names, gap = dimension('gap', row.gap), inline = row.inline }
    end
    if not seen.seekbar then
        raise(std.ValueError('Shell.body: missing seekbar'))
    end
    return spec
end

-- The private snapshot never escapes, including through a derived preset.
---@return fun(): ShellSpec
function ShellBuilder:freeze()
    local frozen = snapshot(self.spec)
    return function ()
        return snapshot(frozen)
    end
end

---@return ShellBuilder
function M.base()
    local right = { 'fullscreen', 'loop', 'ontop', 'settings', 'right_controls', 'info', 'screenshot', 'download' }
    return ShellBuilder()
        :group('window', { 'minimize', 'fullscreen', 'close' })
        :group('pairs', { 'jump', 'chapter', 'playlist' })
        :group('left', { 'audio', 'subtitle', 'volume', 'volume_slider', 'left_controls' })
        :group('right', right)
        :thresholds({
            audio = 500,
            subtitle = 600,
            volume = 700,
            volume_slider = 900,
            fullscreen = 250,
            loop = 600,
            ontop = 700,
            settings = 450,
            info = 500,
            screenshot = 300,
            download = 400
        }, 100)
end

M.original = M.base()
    :row({ 'time_left', 'chapter', 'time_right' }, 34, true)
    :row({ 'seekbar' }, 5)
    :row({ 'description' }, 16)
    :row({ 'title' }, 1)
    :freeze()

M.reduced = M.base()
    :row({ 'time_left', 'seekbar', 'time_right' }, 34)
    :row({ 'title', 'description' }, 2)
    :row({ 'chapter' }, 0)
    :freeze()

M.ShellBuilder = ShellBuilder
return M
