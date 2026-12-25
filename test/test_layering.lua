-- Layering guard: the framework layers must stay host agnostic.
--
-- The whole point of elxosc is that foundation / painting / text / scheduler /
-- layout / render / widgets / material / backends, player and Define stay mpv-free.
-- This test fails the suite if one of those starts
-- requiring mpv. Everything else (host/, entry points, tests, examples/design
-- sketches) is free to use mpv.

-- See the note in test_widget.lua: the `std.class` / optional-ownership
-- diagnostics are disabled across the suite.
---@diagnostic disable: undefined-field, inject-field, need-check-nil, preferred-local-alias, unused

local F = require('framework')

local self_path = debug.getinfo(1, 'S').source:gsub('^@', ''):gsub('\\', '/')
local is_windows = package.config:sub(1, 1) == '\\'

-- Repository root: the directory that holds `lib/`, `player/`, `define/`, `host/`.
local root
do
    local dir = self_path:gsub('/[^/]*$', '')
    root = dir:match('/test$') and dir:gsub('/test$', '') or '.'
end

--- Real-host tests stage extra copies of the application under tmp/.
--- Scan the production roots directly so those copies cannot affect the guard.
---@return string[] paths
local function list_lua_files()
    local dirs = {}
    for _, name in ipairs({ 'lib', 'player', 'define', 'host' }) do
        local path = root .. '/' .. name
        dirs[#dirs + 1] = '"' .. (is_windows and path:gsub('/', '\\') .. '\\*.lua' or path) .. '"'
    end
    local paths = table.concat(dirs, ' ')
    local command = is_windows and 'dir /b /s ' .. paths or 'find ' .. paths .. ' -name "*.lua"'
    local files = { root .. '/main.lua' }
    local handle = io.popen(command)
    if not handle then
        return files
    end
    for line in handle:lines() do
        if line ~= '' then
            files[#files + 1] = line:gsub('\\', '/')
        end
    end
    handle:close()
    return files
end

---@param path string
---@return string?
local function read_file(path)
    local handle = io.open(path, 'r')
    if not handle then
        return nil
    end
    local content = handle:read('*a')
    handle:close()
    return content
end

--- Framework directories that must never reach for mpv.
---@param path string
---@return boolean
local function is_framework(path)
    return path:match('/lib/') ~= nil or path:match('/define/') ~= nil or path:match('/player/') ~= nil
end

--- Matches `require 'mp'`, `require("mp.utils")`, `require 'mp.assdraw'` ...
local MP_REQUIRE = "require%s*%(?%s*[\"']mp[%.\"']"

---@param content string
---@return string?
local function first_mp_require(content)
    for line in (content .. '\n'):gmatch('([^\n]*)\n') do
        local code = line:gsub('%-%-.*$', '')
        if code:find(MP_REQUIRE) then
            return (line:gsub('^%s+', ''):gsub('%s+$', ''))
        end
    end
end

F.section('layering: the framework stays mpv-free')

local files = list_lua_files()

F.test('scans every production layer', function ()
    for _, layer in ipairs({ 'lib', 'player', 'define', 'host' }) do
        local found = false
        for _, path in ipairs(files) do
            if path:find('/' .. layer .. '/', 1, true) then
                found = true
                break
            end
        end
        F.ok(found, 'scanned ' .. layer)
    end
end)

F.test('no framework module requires mp', function ()
    local offenders = {}
    for _, path in ipairs(files) do
        if is_framework(path) then
            local content = read_file(path)
            local line = content and first_mp_require(content)
            if line then
                offenders[#offenders + 1] = path .. ' -> ' .. line
            end
        end
    end
    F.eq(#offenders, 0, 'framework modules reaching for mpv: ' .. table.concat(offenders, ' ; '))
end)

F.test('lib cannot require player, Define or host modules', function ()
    local offenders = {}
    for _, path in ipairs(files) do
        if path:match('/lib/') then
            for line in ((read_file(path) or '') .. '\n'):gmatch('([^\n]*)\n') do
                local code = line:gsub('%-%-.*$', '')
                local target = code:match("require%s*%(?%s*['\"]([^'\"]+)['\"]")
                if target
                    and (target == 'player' or target == 'define'
                        or target:match('^player%.') or target:match('^define%.')
                        or target:match('^host%.')) then
                    offenders[#offenders + 1] = path .. ' -> ' .. target
                end
            end
        end
    end
    F.eq(#offenders, 0, 'framework application imports: ' .. table.concat(offenders, '; '))
end)

F.test('basic widgets never require Material sources or collectors', function ()
    local offenders = {}
    for _, path in ipairs(files) do
        if path:match('/lib/src/widgets/') then
            for line in ((read_file(path) or '') .. '\n'):gmatch('([^\n]*)\n') do
                local code = line:gsub('%-%-.*$', '')
                local target = code:match("require%s*%(?%s*['\"]([^'\"]+)['\"]")
                if target and (target == 'material' or target:match('^src%.material')) then
                    offenders[#offenders + 1] = path .. ' -> ' .. target
                end
            end
        end
    end
    F.eq(#offenders, 0, 'widgets Material imports: ' .. table.concat(offenders, '; '))
end)

F.test('ASS measurement stays in host and offline sample builders stay out of runtime', function ()
    local offenders = {}
    for _, path in ipairs(files) do
        if is_framework(path) or path:match('/host/') or path:match('/main%.lua$') then
            local content = read_file(path) or ''
            for line in (content .. '\n'):gmatch('([^\n]*)\n') do
                local code = line:gsub('%-%-.*$', '')
                if (is_framework(path) and code:find("require%s*%(?%s*[\"']host%.ass_measure[\"']"))
                    or code:find("require%s*%(?%s*[\"']tools%.ass_measure_samples[\"']") then
                    -- The explicit real-host driver is a test entry, not runtime.
                    if not path:match('/test/') then
                        offenders[#offenders + 1] = path
                    end
                end
            end
        end
    end
    F.eq(#offenders, 0, 'runtime modules loading offline measurement: ' .. table.concat(offenders, '; '))
end)

F.test('the host layer really does use mp (sanity)', function ()
    local quote = string.char(39)
    local needle = 'require ' .. quote .. 'mp' .. quote
    local content = read_file(root .. '/host/mpv_app.lua')
    F.ok(content ~= nil and content:find(needle, 1, true) ~= nil, 'host/mpv_app.lua requires mp')
end)
