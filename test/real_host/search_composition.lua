-- A standalone mpv peer. Load with elxosc and --script-opts=search-case=slot-v2.
local mp = require 'mp'
local utils = require 'mp.utils'
local mode = mp.get_opt('search-case') or 'normal'

local function submit(scope, code, manifest)
    mp.commandv('script-message-to', 'elxosc', 'define', scope, code, utils.format_json(manifest))
end

local function finder()
    submit(
        'finder',
        [[
        local host, player = require('mp'), require('player')
        local builds, clicks = 0, 0
        local function render(ctx)
            local api = ctx:try_import('ext.subtitles.search')
            local location = ctx.slot == 'ext.subtitles.tools' and 'tool' or 'popup'
            builds = builds + 1
            host.set_prop('user-data/search-builds', location .. ':' .. builds)
            local button = player.PlayerControlButton({ icon = 'science', on_click = function ()
                clicks = clicks + 1
                local result = api and api.execute() or 'local'
                host.set_prop('user-data/search-result', result .. ':' .. clicks)
                host.commandv('show-text', location .. ': ' .. result)
            end })
            if location == 'tool' then
                return button
            end
            return player.PlayerExtensionPopupRow({ label = 'Search', trailing = button })
        end
        bind({ name = 'search', targets = {
            { slot = 'ext.subtitles.tools', build = render },
            { slot = 'player.controls.extension_popup', build = render }
        } })
    ]], { optional = { 'ext.subtitles.search' } }
    )
end

local function manager()
    if mode == 'absent' then
        return
    end
    local code = [[
        local slots, widgets = require('define.bind'), require('widgets')
        mod('search', { execute = function () return 'manager' end })
        local tools = slots.SlotWrap(slots.SlotSpec({
            id = 'ext.subtitles.tools', default_op = 'append', append_limit = 1,
            builder = function (items) return items[1] or widgets.SizedBox.shrink() end
        }))
        bind('app.extension', widgets.Stack({ children = {
            widgets.Positioned({ left = 100, top = 100, width = 36, height = 36, child = tools })
        } }))
    ]]
    if mode == 'failed' then
        code = code .. 'missing()'
    end
    submit('subtitles', code, {
        provides = {
            modules = { search = mode == 'api-v2' and 2 or 1 },
            slots = { tools = mode == 'slot-v2' and 2 or 1 }
        }
    })
end

mp.add_timeout(0.05, function ()
    if mode == 'manager-first' then
        manager()
        finder()
    else
        finder()
        manager()
    end
    if mode == 'replace' then
        mp.commandv(
            'script-message-to', 'elxosc', 'define', 'third',
            [[
            bind('app.extension', require('widgets').SizedBox.shrink(), { op = 'replace' })
        ]]
        )
    end
end)
