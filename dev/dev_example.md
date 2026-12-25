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

#### 导出、依赖和回退

下面每条消息都可由独立的 mpv 脚本发送。提供方显式导出查询函数，必需消费者可先投递，
由宿主在提供方成功后执行。声明里的名字使用主版本 1。

```lua
mp.commandv('script-message-to', 'elxosc', 'define', 'subtitles', [[
    mod('search', { execute = function () print('manager') end })
]], '{"provides":{"modules":["search"]}}')

mp.commandv('script-message-to', 'elxosc', 'define', 'consumer', [[
    local api = require('ext.subtitles.search')
    bind('player.controls.left', require('player').PlayerControlButton({ icon = 'science', on_click = api.execute }))
]], '{"requires":["ext.subtitles.search"]}')
```

以下扩展可单独运行。管理器未在入选描述中提供工具区时，只在右侧显示按钮。点击时是否
使用管理器查询，取决于模块是否兼容。仅在工厂执行期间使用上下文。

```lua
mp.commandv('script-message-to', 'elxosc', 'define', 'finder', [[
    local player = require('player')
    local function button(ctx)
        local api = ctx:try_import('ext.subtitles.search')
        return player.PlayerControlButton({ icon = 'science',
            on_click = api and api.execute or function () print('local') end })
    end
    bind({ name = 'search', targets = {
        { slot = 'ext.subtitles.tools', build = button },
        { slot = 'player.controls.right', build = button }
    } })
]], '{"optional":["ext.subtitles.search"]}')
```

迁移相对定位时，将裸名改为 `ext.<scope>.<name>`，把旧的 `default:1` 等下标替换成位置方
公布的内置锚点。匿名项没有可持久引用的名称。完整模板见[类型生成说明](../meta/README.md)。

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
