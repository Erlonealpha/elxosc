-- This file is part of elxosc and is released under the terms of the MIT license.
-- Copyright (C) 2026 ErloneAlpha

-- Pointer/key input for the mpv host.
--
-- Follows uosc's `lib/cursor.lua` where it matters:
--   * the pointer comes from the `mouse-pos` property (pixel centres, +0.5);
--   * mouse buttons/wheel are captured through named key-binding sections;
--   * sections have mouse areas, so ordinary clicks still reach mpv's default
--     bindings outside interactive render regions.

---@namespace elxosc
---@using elxosc
---@using elxosc.host

local mp = require 'mp'

local std = require 'elxlibs.std'
local geometry = require 'src.foundation.geometry'
local pointer_event = require 'src.foundation.pointer_event'
local key_event = require 'src.foundation.key_event'
local region_snapshot = require 'src.render.region_snapshot'

local raise = std.raise
local floor = math.floor
local ceil = math.ceil
local huge = math.huge
local type = type
local pcall = pcall
local error = error
local pairs = pairs
local tostring = tostring
local ipairs = ipairs
local table = table
local debug_msgf = rawget(_G, 'debug_msgf') or function (...) end
local debug_msg = rawget(_G, 'debug_msg') or function (...) end
local Offset = geometry.Offset
local PointerEvent = pointer_event.PointerEvent
local KeyEvent = key_event.KeyEvent
local RegionSnapshot = region_snapshot.RegionSnapshot

---@class mod.host.mpv_input
local M = {}

---@param value number
---@return integer
local function pixel_floor(value)
    return floor(value) --[[@as integer]]
end

---@param value number
---@return integer
local function pixel_ceil(value)
    return ceil(value) --[[@as integer]]
end

local INPUT_SECTION = 'elxosc-input'
local WHEEL_SECTION = 'elxosc-wheel'
local NAVIGATION_SECTION = 'elxosc-navigation'
local TEXT_INPUT_SECTION = 'elxosc-text-input'
local BINDING_FLAGS = 'allow-hide-cursor'
local owned_sections = {}

---@class host.MpInputOwner: RenderOwner
---@field clear_hover             fun(self: MpInputOwner)
---@field cancel_pointer          fun(self: MpInputOwner)
---@field dispatch_pointer_result fun(self: MpInputOwner, event: PointerEvent): DispatchResult
---@field has_pointer_capture     fun(self: MpInputOwner): boolean
---@field pointer_regions         fun(self: MpInputOwner): PointerRegion[]
---@field region_snapshot         (fun(self: MpInputOwner): RegionSnapshot)?

---@class host.MpInputOptions
---@field owner                MpInputOwner                                 receives structured pointer events
---@field get_viewport         fun(): Rect                                  returns the current root-space viewport
---@field notify_activity      fun(x: number?, y: number?, viewport: Rect?) informs application visibility policies
---@field notify_leave         fun()?                                       informs application when the pointer leaves the window
---@field request_frame        fun()                                        schedules a frame after input
---@field get_can_pop          (fun(): boolean)?                            whether an ESC action is currently claimed
---@field get_wants_text_input (fun(): boolean)?                            whether a text input holds keyboard focus
---@field handle_key           (fun(event: KeyEvent): boolean)?             dispatches a structured key event

---@class host.MpInput: std.object
---@field owner                 MpInputOwner
---@field get_viewport          fun(): Rect
---@field notify_activity       fun(x: number?, y: number?, viewport: Rect?)
---@field notify_leave          fun()
---@field request_frame         fun()
---@field get_can_pop           fun(): boolean
---@field get_wants_text_input  fun(): boolean
---@field handle_key            fun(event: KeyEvent): boolean?
---@field hover                 boolean
---@field _regions              PointerRegion[]
---@field _snapshot             RegionSnapshot?
---@field _last_viewport        Rect?
---@field _last_pressed_section string?
---@field _last_pressed         boolean?
---@field _defined_sections     table<string, true>
---@field _active_sections      table<string, Rect>
---@field _section_order        string[]
---@field _input_sections       string[]
---@field _wheel_sections       string[]
---@field _navigation_enabled   boolean
---@field _text_input_enabled   boolean
---@field _text_input_bindings  string[]
---@field _pressed_section      string?
---@field _buttons              table<PointerButton, true>
---@field _cancelled_buttons    table<PointerButton, true>
---@field _mouse_callback       fun(name: string, mouse: table)?
---@field _shutdown             boolean
---@field _ui_guard_active      boolean
---@field _saved_window_drag    boolean?
---@field _saved_cursor_hide    any
---@overload fun(options: MpInputOptions?): self
local MpInput = std.class.new('MpInput')

---@param options MpInputOptions?
function MpInput:__init(options)
    options = options or {}
    if options.owner == nil then
        raise(std.TypeError('MpInput.owner is required'))
    end
    if type(options.get_viewport) ~= 'function' then
        raise(std.TypeError('MpInput.get_viewport is required'))
    end
    if type(options.notify_activity) ~= 'function' then
        raise(std.TypeError('MpInput.notify_activity is required'))
    end
    if type(options.request_frame) ~= 'function' then
        raise(std.TypeError('MpInput.request_frame is required'))
    end
    self.owner = options.owner
    self.get_viewport = options.get_viewport
    self.notify_activity = options.notify_activity
    self.notify_leave = type(options.notify_leave) == 'function' and options.notify_leave or function () end
    self.request_frame = options.request_frame
    self.get_can_pop = type(options.get_can_pop) == 'function' and options.get_can_pop or function () return false end
    self.get_wants_text_input = type(options.get_wants_text_input) == 'function' and options.get_wants_text_input
        or function () return false end
    self.handle_key = type(options.handle_key) == 'function' and options.handle_key or function () return false end
    self.x, self.y = huge, huge
    self.hover = false
    self._pressed = false
    self._regions = {}
    self._snapshot = nil
    self._last_viewport = nil
    self._last_pressed_section = nil
    self._last_pressed = nil
    self._defined_sections = {}
    self._active_sections = {}
    self._section_order = {}
    self._input_sections = {}
    self._wheel_sections = {}
    self._navigation_enabled = false
    self._text_input_enabled = false
    self._text_input_bindings = {}
    self._pressed_section = nil
    self._buttons = {}
    self._mouse_callback = nil
    self._shutdown = false
    self._ui_guard_active = false
    self._saved_window_drag = nil
    self._saved_cursor_hide = nil
    local ok, err = pcall(function ()
        self:_clear_owned_sections()
        self:_bind_mouse()
        self:_bind_keys()
        self:_clear_mouse_areas()
    end)
    if not ok then
        pcall(self.shutdown, self)
        error(err, 0)
    end
end

---@return Offset
function MpInput:_point()
    return Offset(self.x, self.y)
end

function MpInput:_refresh_position()
    local mouse = mp.get_property_native('mouse-pos')
    if mouse then
        self.x, self.y = mouse.x + 0.5, mouse.y + 0.5
    end
end

function MpInput:_bind_mouse()
    self._mouse_callback = function (_, mouse)
        if self._shutdown then
            return
        end
        if not mouse then
            return
        end
        if not mouse.hover then
            local changed = false
            if self.hover then
                self.hover = false
                self.owner:clear_hover()
                changed = true
            end
            if self._pressed then
                self.owner:cancel_pointer()
                self._pressed = false
                self._pressed_section = nil
                self:update_regions()
                changed = true
            end
            self:_release_ui_guard()
            self._buttons = {}
            self.notify_leave()
            if changed then
                self.request_frame()
            end
            return
        end
        self.x, self.y = mouse.x + 0.5, mouse.y + 0.5
        self.hover = true
        self:_dispatch('move')
    end
    mp.observe_property('mouse-pos', 'native', self._mouse_callback)
end

---@return PointerButtons
local function copy_buttons(buttons)
    local copy = {}
    for button, pressed in pairs(buttons) do
        copy[button] = pressed
    end
    return copy
end

---@param data any?
---@return number?
---@return number?
local function wheel_delta(data)
    if type(data) == 'number' then
        return nil, data
    end
    if type(data) == 'table' then
        return data.x, data.y
    end
    return nil, nil
end

---@return boolean
local function has_position(input)
    return input.x == input.x and input.y == input.y and input.x ~= huge and input.y ~= huge and input.x ~= -huge
        and input.y ~= -huge
end

---@param event   string
---@param data    any?
---@param section string?
function MpInput:_dispatch(event, data, section, modifiers)
    if self._shutdown then
        return
    end
    debug_msgf('MpInput:_dispatch(%s)', event)
    if event == 'down' or event == 'double' or (event == 'up' and self._pressed) then
        self:_refresh_position()
    end
    if event == 'move' or event == 'down' or event == 'double' or event == 'wheel' then
        self.notify_activity(self.x, self.y, self:_viewport_rect())
    end
    if not has_position(self) then
        return
    end
    local button
    if event == 'down' or event == 'up' or event == 'double' then
        button = data
        if event == 'down' and button ~= nil then
            self._buttons[button] = true
        elseif event == 'up' and button ~= nil then
            self._buttons[button] = nil
        end
    end
    local delta_x, delta_y
    if event == 'wheel' then
        delta_x, delta_y = wheel_delta(data)
    end
    local pointer = PointerEvent(event, self:_point(), data, {
        pointer_id = 1,
        button = button,
        buttons = copy_buttons(self._buttons),
        click_count = event == 'double' and 2 or nil,
        delta_x = delta_x,
        delta_y = delta_y,
        modifiers = modifiers,
        source = 'mouse',
        timestamp = mp.get_time()
    })
    local result = self.owner:dispatch_pointer_result(pointer)
    if event == 'down' then
        if result.capture and not self._pressed then
            self._pressed = true
            self._pressed_section = section
        end
        self:update_regions()
    elseif event == 'up' then
        if not self.owner:has_pointer_capture() then
            self._pressed = false
            self._pressed_section = nil
        end
        self:update_regions()
    end
    self:_sync_ui_guard()
    self.request_frame()
end

---@return boolean
function MpInput:_is_pointer_in_ui()
    if self._pressed then
        return true
    end
    if not self.hover or not has_position(self) then
        return false
    end
    local px, py = self.x, self.y
    for _, region in ipairs(self._regions) do
        local rect = region.rect
        if px >= rect.left and px < rect.right and py >= rect.top and py < rect.bottom then
            return true
        end
    end
    return false
end

function MpInput:_release_ui_guard()
    if not self._ui_guard_active and self._saved_window_drag == nil and self._saved_cursor_hide == nil then
        return
    end
    self._ui_guard_active = false
    if self._saved_window_drag ~= nil then
        local saved = self._saved_window_drag
        self._saved_window_drag = nil
        if type(mp.set_property_bool) == 'function' then
            pcall(mp.set_property_bool, 'window-dragging', saved)
        elseif type(mp.set_property_native) == 'function' then
            pcall(mp.set_property_native, 'window-dragging', saved)
        elseif type(mp.set_property) == 'function' then
            pcall(mp.set_property, 'window-dragging', saved and 'yes' or 'no')
        end
    end
    if self._saved_cursor_hide ~= nil then
        local saved = self._saved_cursor_hide
        self._saved_cursor_hide = nil
        if type(mp.set_property) == 'function' then
            pcall(mp.set_property, 'cursor-autohide', tostring(saved))
        end
    end
end

function MpInput:_sync_ui_guard()
    if self._shutdown then
        self:_release_ui_guard()
        return
    end
    local should_guard = self:_is_pointer_in_ui()
    if should_guard == self._ui_guard_active then
        return
    end
    if should_guard then
        self._ui_guard_active = true
        if type(mp.get_property_native) == 'function' then
            local ok_wd, wd = pcall(mp.get_property_native, 'window-dragging')
            if ok_wd and wd == true then
                self._saved_window_drag = true
                if type(mp.set_property_bool) == 'function' then
                    pcall(mp.set_property_bool, 'window-dragging', false)
                elseif type(mp.set_property_native) == 'function' then
                    pcall(mp.set_property_native, 'window-dragging', false)
                elseif type(mp.set_property) == 'function' then
                    pcall(mp.set_property, 'window-dragging', 'no')
                end
            end
        end
        if type(mp.get_property_native) == 'function' and type(mp.set_property) == 'function' then
            local ok_ca, ca = pcall(mp.get_property_native, 'cursor-autohide')
            if ok_ca and (type(ca) == 'number' or ca == 'always') then
                self._saved_cursor_hide = ca
                pcall(mp.set_property, 'cursor-autohide', 'no')
            end
        end
    else
        self:_release_ui_guard()
    end
end

---@param index int
function MpInput:_input_section(index)
    return index == 1 and INPUT_SECTION or INPUT_SECTION .. '-' .. tostring(index)
end

---@param section string
function MpInput:_register_section(section)
    owned_sections[section] = true
end

function MpInput:_clear_owned_sections()
    for section in pairs(owned_sections) do
        self:_disable_section(section)
    end
    owned_sections = {}
end

---@param index int
function MpInput:_wheel_section(index)
    return index == 1 and WHEEL_SECTION or WHEEL_SECTION .. '-' .. tostring(index)
end

---@param section string
function MpInput:_define_input_section(section)
    if self._defined_sections[section] then
        return
    end
    self:_register_section(section)
    self._defined_sections[section] = true
    mp.set_key_bindings({
        {
            'mbtn_left',
            function () self:_dispatch('up', 'left', section) end,
            function ()
                self:_dispatch('down', 'left', section)
            end
        },
        {
            'mbtn_right',
            function () self:_dispatch('up', 'right', section) end,
            function ()
                self:_dispatch('down', 'right', section)
            end
        },
        {
            'mbtn_mid',
            function () self:_dispatch('up', 'middle', section) end,
            function ()
                self:_dispatch('down', 'middle', section)
            end
        },
        {
            'shift+mbtn_left',
            function ()
                self:_dispatch('up', 'left', section, { shift = true })
            end,
            function ()
                self:_dispatch('down', 'left', section, { shift = true })
            end
        },
        {
            'shift+mbtn_right',
            function ()
                self:_dispatch('up', 'right', section, { shift = true })
            end,
            function ()
                self:_dispatch('down', 'right', section, { shift = true })
            end
        },
        {
            'shift+mbtn_mid',
            function ()
                self:_dispatch('up', 'middle', section, { shift = true })
            end,
            function ()
                self:_dispatch('down', 'middle', section, { shift = true })
            end
        },
        { 'mbtn_left_dbl', function () self:_dispatch('double', 'left', section) end },
        { 'mbtn_right_dbl', function () self:_dispatch('double', 'right', section) end }
    }, section, 'force')
end

---@param section string
function MpInput:_define_wheel_section(section)
    if self._defined_sections[section] then
        return
    end
    self:_register_section(section)
    self._defined_sections[section] = true
    mp.set_key_bindings({
        { 'wheel_up', function () self:_dispatch('wheel', 1) end },
        { 'wheel_down', function () self:_dispatch('wheel', -1) end },
        { 'wheel_left', function () self:_dispatch('wheel', { x = -1, y = 0 }) end },
        { 'wheel_right', function () self:_dispatch('wheel', { x = 1, y = 0 }) end }
    }, section, 'force')
end

---@param section string
function MpInput:_define_navigation_section(section)
    self:_register_section(section)
    mp.set_key_bindings({
        {
            'ESC',
            function ()
                self:_dispatch_key('ESC')
            end
        },
        {
            'TAB',
            function ()
                self:_dispatch_key('TAB')
            end
        },
        {
            'shift+TAB',
            function ()
                self:_dispatch_key('TAB', { shift = true })
            end
        },
        {
            'ENTER',
            function ()
                self:_dispatch_key('ENTER')
            end
        }
    }, section, 'force')
end

local TEXT_INPUT_PRINTABLE_KEYS = {
    { 'a', 'a' }, { 'b', 'b' }, { 'c', 'c' }, { 'd', 'd' }, { 'e', 'e' }, { 'f', 'f' }, { 'g', 'g' }, { 'h', 'h' },
    { 'i', 'i' }, { 'j', 'j' }, { 'k', 'k' }, { 'l', 'l' }, { 'm', 'm' }, { 'n', 'n' }, { 'o', 'o' }, { 'p', 'p' },
    { 'q', 'q' }, { 'r', 'r' }, { 's', 's' }, { 't', 't' }, { 'u', 'u' }, { 'v', 'v' }, { 'w', 'w' }, { 'x', 'x' },
    { 'y', 'y' }, { 'z', 'z' }, { 'A', 'A' }, { 'B', 'B' }, { 'C', 'C' }, { 'D', 'D' }, { 'E', 'E' }, { 'F', 'F' },
    { 'G', 'G' }, { 'H', 'H' }, { 'I', 'I' }, { 'J', 'J' }, { 'K', 'K' }, { 'L', 'L' }, { 'M', 'M' }, { 'N', 'N' },
    { 'O', 'O' }, { 'P', 'P' }, { 'Q', 'Q' }, { 'R', 'R' }, { 'S', 'S' }, { 'T', 'T' }, { 'U', 'U' }, { 'V', 'V' },
    { 'W', 'W' }, { 'X', 'X' }, { 'Y', 'Y' }, { 'Z', 'Z' }, { '0', '0' }, { '1', '1' }, { '2', '2' }, { '3', '3' },
    { '4', '4' }, { '5', '5' }, { '6', '6' }, { '7', '7' }, { '8', '8' }, { '9', '9' }, { '-', '-' }, { '_', '_' },
    { '.', '.' }, { ',', ',' }, { ':', ':' }, { ';', ';' }, { '/', '/' }, { '\\', '\\' }, { '+', '+' }, { '=', '=' },
    { '!', '!' }, { '@', '@' }, { 'SHARP', '#' }, { '$', '$' }, { '%', '%' }, { '^', '^' }, { '&', '&' }, { '*', '*' },
    { '(', '(' }, { ')', ')' }, { '[', '[' }, { ']', ']' }, { '{', '{' }, { '}', '}' }, { '<', '<' }, { '>', '>' },
    { '?', '?' }, { '~', '~' }, { '`', '`' }, { "'", "'" }, { '"', '"' }, { '|', '|' }, { 'KP0', '0' }, { 'KP1', '1' },
    { 'KP2', '2' }, { 'KP3', '3' }, { 'KP4', '4' }, { 'KP5', '5' }, { 'KP6', '6' }, { 'KP7', '7' }, { 'KP8', '8' },
    { 'KP9', '9' }, { 'KP_DEC', '.' }, { 'KP_ADD', '+' }, { 'KP_SUBTRACT', '-' }, { 'KP_MULTIPLY', '*' },
    { 'KP_DIVIDE', '/' }
}

---@param section string
function MpInput:_define_text_input_section(section)
    self:_register_section(section)
    local function bind_spec(key_name, handler, repeatable)
        return { key = key_name, handler = handler, repeatable = repeatable == true }
    end
    local function space_handler()
        self:_dispatch_key('SPACE', nil, ' ')
    end
    local function bs_handler()
        self:_dispatch_key('BS')
    end
    local function del_handler()
        self:_dispatch_key('DEL')
    end
    local function left_handler()
        self:_dispatch_key('LEFT')
    end
    local function right_handler()
        self:_dispatch_key('RIGHT')
    end
    local function home_handler()
        self:_dispatch_key('HOME')
    end
    local function end_handler()
        self:_dispatch_key('END')
    end
    local specs = {
        bind_spec('SPACE', space_handler, true), bind_spec('BS', bs_handler, true), bind_spec('DEL', del_handler, true),
        bind_spec('KP_DEL', del_handler, true), bind_spec('LEFT', left_handler, true),
        bind_spec('KP_LEFT', left_handler, true), bind_spec('RIGHT', right_handler, true),
        bind_spec('KP_RIGHT', right_handler, true), bind_spec('HOME', home_handler, false),
        bind_spec('KP_HOME', home_handler, false), bind_spec('END', end_handler, false),
        bind_spec('KP_END', end_handler, false), bind_spec('ENTER', function () self:_dispatch_key('ENTER') end, false),
        bind_spec('KP_ENTER', function () self:_dispatch_key('KP_ENTER') end, false),
        bind_spec('ESC', function () self:_dispatch_key('ESC') end, false),
        bind_spec('Ctrl+a', function () self:_dispatch_key('a', { ctrl = true }) end, false),
        bind_spec('Ctrl+A', function () self:_dispatch_key('A', { ctrl = true }) end, false)
    }
    for _, entry in ipairs(TEXT_INPUT_PRINTABLE_KEYS) do
        local bind_key = entry[1]
        local char = entry[2]
        local function char_handler()
            self:_dispatch_key(bind_key, nil, char)
        end
        specs[#specs + 1] = bind_spec(bind_key, char_handler, true)
    end
    local add_key_binding = rawget(mp, 'add_key_binding')
    local get_script_name = rawget(mp, 'get_script_name')
    if type(add_key_binding) == 'function' and type(get_script_name) == 'function' then
        local script_name = get_script_name()
        local lines = {}
        local names = {}
        for index, spec in ipairs(specs) do
            local binding_name = '__elxosc_text_input_' .. tostring(index)
            add_key_binding(nil, binding_name, spec.handler, spec.repeatable and { repeatable = true } or nil)
            names[#names + 1] = binding_name
            lines[#lines + 1] = spec.key .. ' script-binding ' .. script_name .. '/' .. binding_name
        end
        self._text_input_bindings = names
        mp.commandv('define-section', section, table.concat(lines, '\n'), 'force')
        return
    end
    local bindings = {}
    for index, spec in ipairs(specs) do
        bindings[index] = { spec.key, spec.handler }
    end
    mp.set_key_bindings(bindings, section, 'force')
end

function MpInput:_bind_keys()
    self:_define_input_section(INPUT_SECTION)
    self:_define_wheel_section(WHEEL_SECTION)
    self:_define_navigation_section(NAVIGATION_SECTION)
    self:_define_text_input_section(TEXT_INPUT_SECTION)
    mp.disable_key_bindings(INPUT_SECTION)
    mp.disable_key_bindings(WHEEL_SECTION)
    mp.disable_key_bindings(NAVIGATION_SECTION)
    mp.disable_key_bindings(TEXT_INPUT_SECTION)
end

---@param key       string
---@param modifiers InputModifiers?
---@param text      string?
function MpInput:_dispatch_key(key, modifiers, text)
    if self._shutdown then
        return
    end
    local event = KeyEvent({
        key = key,
        type = 'press',
        modifiers = modifiers,
        text = text,
        timestamp = mp.get_time()
    })
    if self.handle_key(event) then
        self.notify_activity()
        self.request_frame()
    end
end

---@param section string
function MpInput:_clear_mouse_area(section)
    if mp.set_mouse_area then
        mp.set_mouse_area(0, 0, 0, 0, section)
    end
end

function MpInput:_clear_mouse_areas()
    self:_clear_mouse_area(INPUT_SECTION)
    self:_clear_mouse_area(WHEEL_SECTION)
end

---@return Rect
function MpInput:_viewport_rect()
    return self.get_viewport()
end

---@param rect    Rect
---@param section string
function MpInput:_set_mouse_area(rect, section)
    if mp.set_mouse_area then
        mp.set_mouse_area(
            pixel_floor(rect.left), pixel_floor(rect.top), pixel_ceil(rect.right), pixel_ceil(rect.bottom), section
        )
    end
end

---@param section string
function MpInput:_disable_section(section)
    self:_clear_mouse_area(section)
    mp.disable_key_bindings(section)
    self._active_sections[section] = nil
    for index, current in ipairs(self._section_order) do
        if current == section then
            table.remove(self._section_order, index)
            break
        end
    end
end

---@param regions PointerRegion[]
function MpInput:_apply_regions(regions)
    self._input_sections = {}
    self._wheel_sections = {}
    local desired, order = {}, {}
    local viewport = self:_viewport_rect()
    local function add(section, rect, family)
        local area = rect:intersect(viewport)
        if area:is_empty() then
            return
        end
        desired[section] = area
        order[#order + 1] = section
        family[#family + 1] = section
    end
    local down_index, wheel_index = 0, 0
    if self._pressed then
        local section = self._pressed_section or INPUT_SECTION
        self:_define_input_section(section)
        add(section, viewport, self._input_sections)
    else
        for _, region in ipairs(regions) do
            if region.down then
                down_index = down_index + 1
                local section = self:_input_section(down_index)
                self:_define_input_section(section)
                add(section, region.rect, self._input_sections)
            end
            if region.wheel then
                wheel_index = wheel_index + 1
                local section = self:_wheel_section(wheel_index)
                self:_define_wheel_section(section)
                add(section, region.rect, self._wheel_sections)
            end
        end
    end

    -- Remove only obsolete sections. Geometry updates must not reorder mpv's
    -- active stack or allocate new Lua script-binding callbacks.
    for index = #self._section_order, 1, -1 do
        local section = self._section_order[index]
        if not desired[section] then
            self:_disable_section(section)
        end
    end
    local predicted = {}
    for _, section in ipairs(self._section_order) do
        predicted[#predicted + 1] = section
    end
    for _, section in ipairs(order) do
        if not self._active_sections[section] then
            predicted[#predicted + 1] = section
        end
    end
    for index, section in ipairs(order) do
        if predicted[index] ~= section then
            for old_index = #self._section_order, 1, -1 do
                self:_disable_section(self._section_order[old_index])
            end
            break
        end
    end
    for _, section in ipairs(order) do
        local previous = self._active_sections[section]
        ---@type Rect
        local area = desired[section]
        if previous ~= area then
            self:_set_mouse_area(area, section)
        end
        if previous == nil then
            mp.enable_key_bindings(section, BINDING_FLAGS)
        end
        self._active_sections[section] = area
    end
    self._section_order = order
end

function MpInput:_sync_navigation()
    local can_pop = self.get_can_pop() == true
    if can_pop == self._navigation_enabled then
        return
    end
    self._navigation_enabled = can_pop
    if can_pop then
        mp.enable_key_bindings(NAVIGATION_SECTION, BINDING_FLAGS)
    else
        self:_disable_section(NAVIGATION_SECTION)
    end
end

function MpInput:_sync_text_input()
    local wants_text = self.get_wants_text_input() == true
    if wants_text == self._text_input_enabled then
        return
    end
    self._text_input_enabled = wants_text
    if wants_text then
        mp.enable_key_bindings(TEXT_INPUT_SECTION, BINDING_FLAGS)
    else
        self:_disable_section(TEXT_INPUT_SECTION)
    end
end

--- Synchronize RenderOwner regions with mpv sections and mouse areas.
function MpInput:update_regions()
    if self._shutdown then
        return
    end
    if self._pressed and not self.owner:has_pointer_capture() then
        self._pressed = false
        self._pressed_section = nil
        self._buttons = {}
    end
    self:_sync_navigation()
    self:_sync_text_input()
    local snapshot = self.owner.region_snapshot and self.owner:region_snapshot()
        or RegionSnapshot({ generation = 0, regions = self.owner:pointer_regions() })
    local viewport = self:_viewport_rect()
    if snapshot:same_regions(self._snapshot) and viewport == self._last_viewport
        and self._pressed == self._last_pressed and self._pressed_section == self._last_pressed_section then
        self:_sync_ui_guard()
        return
    end
    self._snapshot = snapshot
    self._last_viewport = viewport
    self._last_pressed = self._pressed
    self._last_pressed_section = self._pressed_section
    self._regions = snapshot:regions()
    self:_apply_regions(self._regions)
    self:_sync_ui_guard()
end

--- Cancel host-side pointer capture and restore the normal region policy.
function MpInput:cancel_capture()
    self.owner:cancel_pointer()
    self._pressed = false
    self._pressed_section = nil
    self._buttons = {}
    self:update_regions()
end

--- Release host input resources when the app is shutting down.
function MpInput:shutdown()
    if self._shutdown then
        return
    end
    self._shutdown = true
    self:_release_ui_guard()
    if self._mouse_callback then
        mp.unobserve_property(self._mouse_callback)
        self._mouse_callback = nil
    end
    self.owner:clear_hover()
    self._pressed = false
    self._pressed_section = nil
    self._buttons = {}
    for _, section in ipairs(self._input_sections) do
        self:_disable_section(section)
    end
    for _, section in ipairs(self._wheel_sections) do
        self:_disable_section(section)
    end
    self._input_sections = {}
    self._wheel_sections = {}
    self._navigation_enabled = false
    self._text_input_enabled = false
    self:_clear_owned_sections()
    self:_disable_section(INPUT_SECTION)
    self:_disable_section(WHEEL_SECTION)
    self:_disable_section(NAVIGATION_SECTION)
    self:_disable_section(TEXT_INPUT_SECTION)
    local remove_key_binding = rawget(mp, 'remove_key_binding')
    if type(remove_key_binding) == 'function' and #self._text_input_bindings > 0 then
        for _, binding_name in ipairs(self._text_input_bindings) do
            pcall(remove_key_binding, binding_name)
        end
    end
    self._text_input_bindings = {}
end

M.MpInput = MpInput

return M
