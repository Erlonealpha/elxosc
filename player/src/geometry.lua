-- Resolve a player shell in logical pixels. All visible positions are root-relative.
---@namespace elxosc
---@using elxosc
---@using elxosc.player

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local shell = require 'player.src.shell'
local theme_mod = require 'player.src.theme'
local Rect = geometry.Rect
local max = math.max
local min = math.min
local huge = math.huge
local type = type
local ipairs = ipairs
local defaults = theme_mod.PlayerThemeData()
local presets = { original = shell.original(), reduced = shell.reduced() }

---@class mod.player.src.geometry
local M = {}

---@class player.ShellPlacement
---@field name   string
---@field bounds Rect

---@class player.ShellLayout
---@field content_top         number
---@field viewport            Rect
---@field controller          Rect
---@field window_bar          Rect
---@field window_title        Rect
---@field window_controls     Rect
---@field window              ShellPlacement[]
---@field placements          ShellPlacement[]
---@field center              table<string, Rect>
---@field side                table<string, Rect>
---@field right               table<string, Rect>
---@field visibility          table<string, boolean>
---@field hidden              table<string, string>
---@field scale               number
---@field layout_option       PlayerLayoutOption?
---@field outeroffset         number
---@field persistent_progress Rect
---@field seekbar             Rect
---@field seekbar_expand      number
---@field seekbar_background  Rect
---@field title               Rect?
---@field description         Rect?
---@field chapter             Rect?
---@field separator           Rect?
---@field time_left           Rect?
---@field time_right          Rect?
---@field volume              Rect?
---@field volume_expand       number
---@field volume_background   Rect?
---@field inline_chapter      boolean

---@param name  string
---@param value number
---@return number
local function dimension(name, value)
    if type(value) ~= 'number' or value ~= value or value == huge or value < 0 then
        std.raise(std.ValueError('PlayerLayout.' .. name .. ' must be finite and non-negative'))
    end
    return value
end

---@param options table
---@param name    string
---@return number
local function control_count(options, name)
    local count = dimension(name, options[name] or 0)
    if count % 1 ~= 0 then
        std.raise(std.ValueError('PlayerLayout.' .. name .. ' must be an integer'))
    end
    return count
end

---@param left   number
---@param top    number
---@param width  number
---@param height number
---@return Rect
local function rect(left, top, width, height)
    return Rect.from_ltwh(left, top, max(0, width), max(0, height))
end

---@param g      ShellLayout
---@param name   string
---@param bounds Rect
local function place(g, name, bounds)
    g.visibility[name] = true
    g.placements[#g.placements + 1] = { name = name, bounds = bounds }
end

---@param g       ShellLayout
---@param spec    ShellSpec
---@param options table
---@param theme   PlayerThemeData
local function top_bar(g, spec, options, theme)
    local width = g.viewport:width()
    local role = theme:role('window')
    local cell = options.window_control_width or role.cell_width
    local height = options.window_control_height or role.cell_height
    local step = cell + role.spacing
    local pad = 12
    local names = spec.groups.window
    local count = options.window_controls ~= false and #names or 0
    local box = options.window_control_box_width or theme.window_control_box_width
    local actual = count > 0 and min(width, max(box, count * step - role.spacing)) or 0
    local left = width - actual
    g.window_controls = rect(left, 0, actual, height)
    g.window_title = rect(pad, 0, left - pad * 2, height)
    if options.top_bar_visible == false or height > g.viewport:height() then
        return
    end
    -- Keep the closing action at the trailing edge even if leading cells must collapse.
    for i = 1, count do
        local x = actual - cell - (count - i) * step
        if x >= 0 then
            g.window[#g.window + 1] = { name = names[i], bounds = rect(x, 0, cell, height) }
        end
    end
    g.visibility.window_controls = #g.window > 0 or options.custom_window == true
    g.visibility.window_title = options.window_title ~= false and g.window_title:width() > 0
end

local pair_ids = {
    jump = { 'jump_back', 'jump_forward' },
    chapter = { 'chapter_prev', 'chapter_next' },
    playlist = { 'playlist_prev', 'playlist_next' }
}

---@param g       ShellLayout
---@param spec    ShellSpec
---@param options table
---@param theme   PlayerThemeData
---@param y       number
---@return number half_width
local function transport(g, spec, options, theme, y)
    local mid = g.viewport:width() / 2
    local play = theme:role('play')
    local middle = theme:role('middle')
    local half = play.cell_width / 2
    if mid < half or y < g.content_top + play.cell_height / 2 or y + play.cell_height / 2 > g.viewport:height() then
        g.hidden.play = 'space'
        return mid
    end
    g.center.play = rect(mid - half, y - play.cell_height / 2, play.cell_width, play.cell_height)
    place(g, 'play', g.center.play)
    local enabled = {
        jump = options.jump_buttons == true,
        chapter = options.chapter_skip_buttons ~= false,
        playlist = options.track_nextprev_buttons ~= false
    }
    local step = middle.cell_width + middle.spacing
    local offset = step
    for _, group in ipairs(spec.groups.pairs) do
        local names = assert(pair_ids[group])
        local edge = offset + middle.cell_width / 2
        if enabled[group] and edge <= mid then
            for i, name in ipairs(names) do
                local x = mid + (i == 1 and -offset or offset)
                g.center[name] = rect(
                    x - middle.cell_width / 2, y - middle.cell_height / 2, middle.cell_width, middle.cell_height
                )
                place(g, name, g.center[name])
            end
            half = edge
            offset = offset + step
        else
            g.hidden[names[1]] = enabled[group] and 'space' or 'disabled'
            g.hidden[names[2]] = g.hidden[names[1]]
        end
    end
    return half
end

---@param g       ShellLayout
---@param spec    ShellSpec
---@param options table
---@param theme   PlayerThemeData
---@param y       number
---@param half    number
local function sides(g, spec, options, theme, y, half)
    local width = g.viewport:width()
    local role = theme:role('side')
    local cell = dimension('side_button_cell_size', options.side_button_cell_size or role.cell_width)
    local gap = dimension('side_button_spacing', options.side_button_spacing or role.spacing)
    local volume = options.volume_control ~= false
    local left = control_count(options, 'left_control_count')
    local right = control_count(options, 'right_control_count')
    local enabled = {
        audio = true,
        subtitle = true,
        volume = volume,
        volume_slider = volume,
        fullscreen = true,
        loop = options.loop_button == true,
        ontop = options.ontop_button ~= false,
        settings = options.settings_button == true,
        info = options.info_button == true,
        screenshot = options.screenshot_button == true,
        download = options.download_button == true and options.is_url == true,
        left_controls = left > 0,
        right_controls = right > 0
    }
    g.visibility.volume_control = volume
    local missing_pairs = (g.center.jump_back and 0 or 1) + (g.center.chapter_prev and 0 or 1)
    g.outeroffset = missing_pairs * spec.pair_discount
    local limit = width / 2 - half - gap
    local slider_width = dimension('volume_width', options.volume_width or theme.volume_width)
    ---@param items    string[]
    ---@param target   table<string, Rect>
    ---@param trailing boolean
    local function flow(items, target, trailing)
        local cursor = spec.inset
        for _, name in ipairs(items) do
            local count = name == 'left_controls' and left or name == 'right_controls' and right or 1
            local slider = name == 'volume_slider'
            local w = slider and slider_width or count * cell + (count - 1) * gap
            local h = slider and 8 or cell
            local start = slider and cursor > spec.inset and cursor - min(gap, 5) or cursor
            local floor = spec.floors[name] or 0
            if not enabled[name] then
                g.hidden[name] = 'disabled'
            elseif width < floor - g.outeroffset or start + w > limit or w <= 0 or y < g.content_top + h / 2
                or (g.center.play and h > g.center.play:height()) or y + h / 2 > g.viewport:height() then
                g.hidden[name] = 'space'
            else
                local x = trailing and width - start - w or start
                local box = rect(x, y - h / 2, w, h)
                if slider then
                    g.volume = box
                    g.volume_expand = max(
                        0, min(theme.volume_hit_expand, start, gap - (cursor - start), (g.center.play:height() - h) / 2)
                    )
                    g.volume_background = rect(x, y - 1, w, 2)
                else
                    target[name] = box
                end
                place(g, name, box)
                cursor = start + w + gap
            end
        end
    end
    flow(spec.groups.left, g.side, false)
    flow(spec.groups.right, g.right, true)
end
-- Bands consume vertical space bottom-up. The track is measured by its ink;
-- the larger slider and preview share a hit box centred on the same line.
---@param g       ShellLayout
---@param spec    ShellSpec
---@param options table
---@param theme   PlayerThemeData
---@param y       number
local function media_rows(g, spec, options, theme, y)
    local width = g.viewport:width()
    local heights = spec.heights
    local time_width = spec.time_width
    local start = spec.inset
    local available = width - start * 2
    local top = g.content_top
    local track = dimension('seekbar_height', options.seekbar_height or theme.seekbar_height)
    local hit = dimension('progress_bar_height', options.progress_bar_height or theme.progress_bar_height)
    local allowed = {
        title = options.show_title ~= false,
        description = options.has_description == true and options.show_description ~= false,
        chapter = options.show_chapter_title ~= false and options.has_chapter ~= false,
        time_left = true,
        time_right = true,
        seekbar = true
    }
    local collapsed = 0
    for index, row in ipairs(spec.rows) do
        local gap = max(row.gap, collapsed)
        local names = {}
        local height = 0
        local has_track = false
        for _, name in ipairs(row.items) do
            if allowed[name] then
                names[#names + 1] = name
                height = max(height, heights[name] or track)
                has_track = has_track or name == 'seekbar'
            else
                g.hidden[name] = 'disabled'
            end
        end
        -- A track can follow any number of collapsible rows. Leave room
        -- for its hit area before allocating optional text below it.
        local reserve_track = index < spec.track_row
            and assert(spec.rows[spec.track_row]).gap + track / 2 + hit / 2 + theme.seekbar_hit_expand
            or 0
        local bottom = min(y - gap, g.center.play.top)
        if #names == 0 then
            collapsed = gap
        elseif has_track and available > 0 and hit > 0 and track > 0 then
            local center = min(bottom - track / 2, g.center.play.top - hit / 2)
            local reserve = spec.track_margin
            local flanked = #names > 1 and available >= 2 * reserve + hit and bottom - height >= top
            if center - hit / 2 >= top then
                local margin = flanked and reserve or 0
                local x = start + margin
                local w = available - margin * 2
                g.seekbar = rect(x, center - hit / 2, w, hit)
                g.seekbar_expand = max(
                    0, min(theme.seekbar_hit_expand, g.seekbar.top - top, g.center.play.top - g.seekbar.bottom)
                )
                g.seekbar_background = rect(x, center - track / 2, w, track)
                -- The expanded seek target is underneath the text targets.
                g.visibility.seekbar = true
                table.insert(g.placements, 1, { name = 'seekbar', bounds = g.seekbar })
                if flanked then
                    local label = max(0, reserve - g.seekbar_expand)
                    g.time_left = rect(start, bottom - height, label, height)
                    g.time_right = rect(width - start - label, bottom - height, label, height)
                    place(g, 'time_row', rect(start, bottom - height, available, height))
                end
                y = center - (flanked and height or track / 2)
            else
                g.hidden.seekbar = 'space'
            end
            collapsed = 0
        elseif available <= 0 or bottom - height < top + reserve_track or has_track then
            collapsed = gap
            for _, name in ipairs(names) do
                g.hidden[name] = 'space'
            end
        elseif row.inline then
            if available >= time_width * 2 then
                local line = rect(start, bottom - height, available, height)
                g.time_left = rect(line.left, line.top, time_width, height)
                g.time_right = rect(line.right - time_width, line.top, time_width, height)
                g.inline_chapter = #names == 3
                g.visibility.chapter = g.inline_chapter
                place(g, 'time_row', line)
                y = line.top
                collapsed = 0
            else
                collapsed = gap
                g.hidden.time_row = 'space'
            end
        else
            local x = start
            -- In a narrow band keep at least half of the space for text.
            local gaps = #names - 1
            local gutter = gaps > 0 and min(spec.column_gap, available / (2 * gaps)) or 0
            local columns = available - gutter * gaps
            local fixed = min(spec.companion_width, columns / #names)
            for _, name in ipairs(names) do
                local h = heights[name]
                local w = name == 'title' and columns - fixed * gaps or fixed
                if #names == 1 and name == 'description' then
                    w = available
                end
                local box = rect(x, bottom - h, w, h)
                g[name] = box
                place(g, name, box)
                x = box.right + gutter
            end
            y = bottom - height
            collapsed = 0
        end
    end
end

---@param spec    ShellSpec
---@param width   number
---@param height  number
---@param options table?
---@return ShellLayout
local function resolve(spec, width, height, options)
    width = dimension('viewport_width', width)
    height = dimension('viewport_height', height)
    options = options or {}
    local theme = options.theme or defaults
    local panel_height = min(height, options.controller_height or theme.controller_height)
    local persistent = min(height, options.persistent_progress_height or theme.persistent_progress_height)
    local empty = rect(0, 0, 0, 0)
    ---@type ShellLayout
    local g = {
        viewport = rect(0, 0, width, height),
        controller = rect(0, height - panel_height, width, panel_height),
        window_bar = rect(0, 0, width, min(height, options.window_bar_height or theme.window_bar_height)),
        window_title = empty,
        window_controls = empty,
        window = {},
        placements = {},
        content_top = 0,
        center = {},
        side = {},
        right = {},
        visibility = { persistent_progress = options.persistent_progress == true },
        hidden = {},
        scale = options.scale or 1,
        inline_chapter = false,
        seekbar = empty,
        seekbar_background = empty,
        seekbar_expand = 0,
        volume_expand = 0,
        persistent_progress = rect(0, height - persistent, width, persistent),
        outeroffset = 0
    }
    top_bar(g, spec, options, theme)
    g.content_top = (g.visibility.window_title or g.visibility.window_controls) and g.window_controls.bottom or 0
    local half_play = theme:role('play').cell_height / 2
    local y = max(height - max(spec.controls_bottom, half_play), g.content_top + half_play)
    local half = transport(g, spec, options, theme, y)
    if g.center.play then
        media_rows(g, spec, options, theme, y)
    end
    sides(g, spec, options, theme, y, half)
    return g
end

---@param layout_option   PlayerLayoutOption
---@param viewport_width  number
---@param viewport_height number
---@param options         table?
---@return ShellLayout
local function geometry_for(layout_option, viewport_width, viewport_height, options)
    local spec = presets[layout_option]
    if not spec then
        std.raise(std.ValueError('PlayerLayout.layout_option must be original or reduced'))
    end
    local g = resolve(spec, viewport_width, viewport_height, options)
    g.layout_option = layout_option
    return g
end

M.resolve = resolve
M.geometry_for = geometry_for
return M
