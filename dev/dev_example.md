## 快速开发示例

在播放器启动时用一次 `define` 投递源码。所有脚本共用 `core.define.window`（默认 0.5 秒），
截止后才执行源码。旧脚本的 `define_start` 和 `define_end` 仍可发送，但不会提前启动扩展。
如果需要发送一次性业务消息，先监听[就绪通知](design/details/DEFINE.md#发送方就绪)，
收到本次会话的 `ready` 和非空地址后再发。紧跟投递发送的消息可能丢失。

#### 快速嵌入开发
```lua
local script_name = mp.get_script_name()
local code = [[
import 'player'

bind('player.controls.right', PlayerTooltip({
    child = PlayerControlButton({
        key = 'example',
        icon = 'example',
        on_click = function()
            print('example click!')
        end,
    }),
    text = 'try click example',
}))
]]
mp.commandv('script-message-to', 'elxosc', 'define', script_name, code)
```

#### 分离UI以及类型化
main.lua
```lua
local script_name = mp.get_script_name()
local file, err = io.open(mp.get_script_directory() .. '/ui.t.lua', 'r')
if file == nil then
    mp.msg.warn('cannot open ui code file,', err)
    return
end
local code = file:read('*a')
file:close()

mp.commandv('script-message-to', 'elxosc', 'define', script_name, code)
```
ui.t.lua
```lua
if false then -- for typing hints
    local builtins = {}
    ---@cast builtins elxosc.meta.Builtins
    import_as = builtins.import_as
    mod = builtins.mod
    bind = builtins.bind
    print = builtins.print
    new_widget = builtins.new_widget
    new_state = builtins.new_state
end

local player = import_as 'player'

local PlayerTooltip = player.PlayerTooltip
local PlayerControlButton = player.PlayerControlButton

bind('player.controls.right', PlayerTooltip({
    child = PlayerControlButton({
        key = 'example',
        icon = 'example',
        on_click = function()
            print('example click!')
        end,
    }),
    text = 'try click example',
}))
```
