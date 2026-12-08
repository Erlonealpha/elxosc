-- Regression for LuaJIT's weak-key (non-ephemeron) collection semantics.
local F = require 'framework'
local player_mod = require 'player.src.context'
local PlayerSnapshot = player_mod.PlayerSnapshot
local PlayerStore = player_mod.PlayerStore

local function collect()
    collectgarbage('collect')
    collectgarbage('collect')
end

F.section('player snapshot: ownership and collection')

F.test('discarded snapshots and nested readonly views are collectible', function ()
    local refs = setmetatable({}, { __mode = 'v' })
    local function create()
        local raw = PlayerSnapshot({ tracks = { { id = 7 } } })
        local view = raw:readonly()
        local tracks = assert(view.tracks)
        refs[1], refs[2], refs[3], refs[4] = raw, view, tracks, tracks[1]
    end
    create()
    collect()
    F.eq(next(refs), nil, 'all discarded references disappear')
end)

F.test('retained snapshot view keeps its backing snapshot usable', function ()
    local view = PlayerSnapshot({ time_pos = 7, tracks = { { id = 3 } } }):readonly()
    collect()
    F.eq(view.time_pos, 7, 'retained view remains readable')
    F.eq(assert(view.tracks)[1].id, 3, 'nested data remains readable')
    F.eq(view:readonly(), view, 'retained view identity is stable')
    F.eq(view:copy({ time_pos = 8 }).time_pos, 8, 'copy works after collection')
end)

F.test('retained nested view keeps its backing data after snapshot release', function ()
    local view = assert(PlayerSnapshot({ tracks = { { id = 3 } } }):get('tracks'))
    collect()
    F.eq(view[1].id, 3, 'nested view owns backing data')
    F.eq(view[1], view[1], 'retained child identity is stable')
    F.raises(function ()
        view[1].id = 4
    end, 'RuntimeError', 'nested data remains read-only')
end)

F.test('retained raw snapshot can recreate a collected view', function ()
    local raw = PlayerSnapshot({ time_pos = 9 })
    local refs = setmetatable({}, { __mode = 'v' })
    local function create()
        refs[1] = raw:readonly()
    end
    create()
    collect()
    F.eq(refs[1], nil, 'unretained view is collectible even with raw snapshot alive')
    F.eq(raw:readonly().time_pos, 9, 'raw snapshot recreates a view')
end)

F.test('live store releases replaced snapshots and readonly views', function ()
    local store = PlayerStore({ time_pos = 0 })
    local refs = setmetatable({}, { __mode = 'v' })
    local function replace()
        for index = 1, 100 do
            refs[index] = store:get()
            store:replace({ time_pos = index })
        end
    end
    replace()
    collect()
    F.eq(next(refs), nil, 'replaced store snapshots disappear')
    F.eq(store:get().time_pos, 100, 'current store value stays alive')
end)

F.test('incremental patch and active shared channels release replaced snapshots and old nested tables', function ()
    local store = PlayerStore({
        media_generation = 1,
        duration = 100,
        time_pos = 0,
        percent_pos = 0,
        cache_state = { ['seekable-ranges'] = { { start = 0, ['end'] = 10 } } },
        track_list = { { id = 1, type = 'audio' } }
    })
    local progress_channel = store:channel('progress')
    local timeline_channel = store:channel('timeline')
    local last_progress, last_timeline = 0, 0
    local sub_progress = progress_channel:subscribe(function (value)
        last_progress = value.progress
    end)
    local sub_timeline = timeline_channel:subscribe(function (value)
        last_timeline = #value.ranges
    end)
    local refs = setmetatable({}, { __mode = 'v' })
    local function churn()
        for index = 1, 80 do
            local view = store:get()
            refs[#refs + 1] = view
            if index % 10 == 0 then
                refs[#refs + 1] = view:get('cache_state')
                store:patch({
                    time_pos = index,
                    percent_pos = index,
                    cache_state = { ['seekable-ranges'] = { { start = 0, ['end'] = index + 10 } } }
                })
            else
                store:patch({ time_pos = index, percent_pos = index })
            end
        end
    end
    churn()
    collect()
    F.eq(next(refs), nil, 'replaced patched snapshots and replaced cache_state views disappear')
    F.close(last_progress, 0.8, 'progress channel stays live with latest value')
    F.eq(last_timeline, 1, 'timeline channel stays live with latest ranges')
    sub_progress:dispose()
    sub_timeline:dispose()
end)
