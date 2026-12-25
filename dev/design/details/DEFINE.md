# Define 协议与 Slot 组装

Define 在初始化期提交扩展贡献。会话与 Slot 组装由 `define/` 实现，mpv 消息和受控订阅由宿主持有。[Define 源码入口](../../../define/README.md) · [宿主接线](../HOST.md#define-与扩展内容)

## 会话与事务

一次发送 `define(scope_id, lua_source[, manifest_json])`。接收时校验和编译，按首份有效登记排列
Scope，同一 Scope 的候选按投递顺序执行到首次成功。声明缺省等同 `{}`。`name`、`version`
是可选的非空展示字符串。`provides.modules`、`provides.slots` 按本地名声明接口，
`requires`、`optional` 按限定全名引用外部模块。每组均可写成接口名到正整数主版本的映射，
或名称数组（主版本 1）。自依赖、重叠依赖、保留名、非法版本与未知字段拒收。
同 Scope 的声明规范化后须一致。无效投递不占用名额，截止前可修正。

例如 `subtitles` 声明 `{"provides":{"modules":{"search":2}}}`，`tools` 声明
`{"requires":{"ext.subtitles.search":2}}`。截止时先冻结声明，按必需模块依赖分批初始化，
同批按登记顺序。缺失、版本不符、环或全部候选失败只阻塞对应必需链。每个候选返回后核对
承诺模块是否均已发布；未声明的本地模块仅供自身使用。Slot 的声明不代表位置已入选。
组合时恢复登记顺序，再按各 Scope 内的绑定顺序处理。可选互引不参与调度。

初始化时 `declared(scope)` 返回独立的声明快照，缺席返回 `nil`。全部尝试结束后
`DefineSession:available(full_name, major)` 查询模块，不执行 loader；返回布尔值和失败原因。
`try_import(scope, full_name)` 仅对该消费者声明过的接口解析实际包，缺席、版本不合或
提供方失败返回 `nil, reason`，加载异常原样上报。此入口供封装阶段使用。

截止后在受限环境执行候选。失败还原顶层绑定、模块与贡献并释放本次受控订阅，随后可尝试
已经排队的下一份。收到执行错误后才发送的新源码留给下次启动。外部命令和共享对象内部
变更无法撤销。独立 Lua 调用者仍可用低层 `DefineSession:define` 同步执行事务。

配置登记、挂载和各层写入在本次尝试中可读，`config.batch` 的回调通过捕获的配置包写入，
不传入原始 Store。初始化期间 `save` 返回 `false, reason`，成功后由交互显式保存。
候选返回后、公开模块和贡献前，宿主核对消息所有权及完整存储路由。允许本次挂载和宿主
默认槽；引用未知存储、借用其他 Scope 的挂载、改变已登记键的路由或持久键冲突都会拒绝
本次候选。失败恢复原层值、脏状态和待解析项，取消订阅，丢弃通知。成功标记后按键合并
通知，分发结束前仍禁止保存。监听器错误单独报告，不会重试已提交源码。回滚时逐项释放订阅，
单个清理错误不阻断剩余清理或配置还原。封存时再次核对完整路由。

生产入口先挂载默认界面。封存后，宿主以 `CompositionAssembler` 组装一次贡献，用新的
Widget 描述更新同一 App 的根。Binding 管挂载、更新与卸载。Define 的内容登记和组装限于
初始化期，运行时由扩展自己的 State、消息、页面和受控数据接口驱动。
[启动入口](../../../main.lua) · [会话回归](../../../test/test_define.lua)

## 插槽与贡献顺序

`SlotWrap(SlotSpec(...))` 由应用在初始化描述中声明公开 Slot。组装输出普通 Widget 描述，
挂载树中没有 Slot wrapper。Widget 的 `id` 和 `child/children` 字段本身不会公开 Slot。
组装复制已初始化的 Widget 数据，支持 direct/dict 存储并保留实际元表，避免重复调用构造器。
普通配置表和 child 数组独立，类、回调、controller 和框架值对象保持身份。

同一 scope 可以登记多个 `bind(slot_id, widget, opts)`。`Contribution` 按登记保存快照。
允许的操作由 SlotSpec 决定，有效 `replace` 优先于 `set` 和 `append`，有效 `set` 优先于
`append`。scope 没有全局优先级。

- `replace` 取最后一个有效贡献，并解析替换内容中的 SlotSpec。
- `set` 保留 Slot host 的组合边界，由首个有效贡献生效，后来者记录诊断。
- `append` 先按数值 priority 从高到低处理，默认值为 0，同值按登记顺序处理。
  `first`、`last`、`before`、`after` 决定实际插入位置。同锚点连续 after 时后处理项更靠近锚点。

贡献、opts 和默认值在收集或组装时复制。具名贡献按 `ext.<scope>.<local>` 编码，同 Scope
跨位置不可重名。旧 `SlotSpec.identity` 回调改为登记时传 `name`。`pos = { after = 'ext.a.x' }` 只认组内完整 ID 或显式内置锚点；匿名追加项
和未命名默认项不可作锚点。调用方设置 `opts.key` 会被拒绝，Widget 自身的 key
保留。非法、未知或最终无法解析的贡献被忽略。诊断记录 Slot 和原因，有对应贡献时也记录
scope 和登记顺序。
Define 不提供运行时解绑、scope shutdown、通用根重建或已挂载树回滚。
[组装器](../../../define/src/slot.lua) · [播放器 Slot](../PLAYER.md#播放器-slot)

## 导入与发布

`import(name)` 将成员注入当前 scope，不返回包。`require` 是 `import_as` 的同函数别名，
返回浅复制的顶层包并保留原有数组键及嵌套值、类和函数的身份。`loader(package, scope_id)`
在返回包上运行。扁平导入在 scope 环境运行 loader，随后恢复 scope-aware 协议函数
`import`、`import_as`、`require`、`mod`、`bind`、`declared`。

导入在 payload 内查当前事务可见的注册表。多级名称精确匹配已登记的包，未知包抛出
`ImportError`。例如 `render` 导出 `RenderStack`，`render.stack` 是独立包。
受保护父包也保护其未登记的子名称。扩展可用 `export.new()` 组织来源，须经 `mod`
发布到 ModuleRegistry。[收集器路径和成员身份](MODULE_LOADING.md#模块加载)

`mod(local_name, exports)` 要求显式导出表，登记时浅复制。省略导出表、重复发布、
冒用宿主包或 `ext.` 前缀均报错。每个 Scope 在自己的事务中按 Lua 顺序读取已发布的本地名。
另一 Scope 在初始化时须用 `requires` 声明，并按 `ext.<scope>.<local>` 全名读取成功提供方的模块。
低层同步 `define` 没有声明收集阶段，由嵌入方安排执行顺序，沿用显式全名导入。
两段按 UTF-8 字节保留 ASCII 字母数字、下划线和连字符，其余转义成大写 `%HH`；
`a.b` 发布 `c` 与 `a` 发布 `b.c` 分别为 `ext.a%2Eb.c`、`ext.a.b%2Ec`。不接受非规范编码。

每次候选使用独立环境。协议函数和宿主配置注册、语言登记、消息接收器的安装权限
只在所属候选执行期间有效。把旧函数存入共享表，同 Scope 重试或其他 Scope 调用都不能
替原候选登记。共享函数应返回 Widget，由调用方在自己的事务中 `bind`。例如：

```lua
-- Scope: subtitles, {"provides":{"modules":["search"]}}
local Text = require('widgets').Text
mod('search', { make = function () return Text('Search') end })
-- Scope: tools, {"requires":["ext.subtitles.search"]}
local search = require('ext.subtitles.search')
bind('app.extension', search.make())
```

## mpv 传输与默认环境

`MpDefine:listen()` 安装接收器，`main.lua` 启动 `core.define.window` 定时器（默认 0.5 秒）。
嵌入方也应在 `listen()` 后由宿主定时器调用 `close()`，让 mpv 分发消息。移除会吞掉事件的
阻塞式 `wait`。`define` 严格接收两或三个参数；错误投递不占用登记。JSON 对象键应唯一，
重复键按解码后最后一次取值处理，仅唯一键对象保证换序等价。
收集在宿主处理定时回调时结束。旧 `define_start` 和 `define_end` 仅兼容接收，不改变截止点。
[Demo](PLAYER_CONTROLS.md#开发-demo) 使用同一队列。`close()` 只执行和封存一次，空窗口也
触发一次 `on_sealed`。关机先于截止则丢弃队列，取消计时和消息监听，不执行待处理源码。

`host/builtins.lua` 显式选择两个类工厂 `new_widget`、`new_state`，以及
`next`/`pairs`/`ipairs`、`tonumber`/`tostring`、`rawequal`/`rawget`/`rawset`、
`select`/`type`/`unpack`、`pcall`/`xpcall`/`error`、`_VERSION`、`math`、`table`。
`rawlen` 和 `utf8` 取决于运行时。宿主另提供 `print`。`MpDefineOptions.builtins` 替换
默认表，组件与值类型通过包导入。库表按原引用共享，给 scope 名称赋值只影响该 scope。
Lua 标准函数和库只提供列出的项，其他能力由宿主显式提供。

`mpv_define` 将外部 elxlib `std` 登记为受保护的独立包，覆盖 builtins 时仍可显式导入。

## 发送方就绪

先监听广播 `elxosc-define-status(session, scope, state, address, reason)`，再投递并向 elxosc
发送 `define_status(scope)` 查询。查询返回相同格式，晚查询保留到退出。`pending` 表示仍在等待，
`ready` 表示提交完成（注册了处理器时 address 非空），`failed` 表示本轮未提交，reason 说明原因。
有效 Scope 在截止前只有错误投递或只查询过状态时，仍可补投。若截止时没有有效候选，
同一 Scope 只广播一次 `failed`（`not registered`）。已登记的候选不受后续非法投递影响。
发送方按会话和 Scope 去重，业务消息发给返回的地址。就绪不代表界面已绘制。旧脚本在
`define_end` 后立即发出的事件可能丢失；可恢复的当前状态优先用属性快照读取。

```lua
local scope = 'my-tools'
local sent = {}
mp.register_script_message('elxosc-define-status', function (session, owner, state, address)
    if owner == scope and state == 'ready' and address ~= '' and not sent[session] then
        sent[session] = true
        mp.commandv('script-message-to', 'elxosc', address, 'refresh')
    end
end)
mp.commandv('script-message-to', 'elxosc', 'define', scope, source)
mp.commandv('script-message-to', 'elxosc', 'define_status', scope)
```

## 延迟绑定

直接绑定按 Lua 顺序求值。延迟形式写作 `bind({ slot = id, build = factory })`，或将
`slot`、`build` 和可选的 `slot_version` 放入非空的 `targets` 数组。只支持追加，目标
不可重复。通用选项与直接绑定共用登记顺序及快照；优先级必须是有限数。

封装时按声明顺序选首个路径稳定、可达且主版本匹配的位置。位置版本默认 1，与模块版本独立。
工厂只在选中后调用一次，须返回 Widget。无权限、工厂抛错或结果无效时终止该项并诊断。
工厂内 `context:try_import(name)` 可按本地名读取本 Scope 后来发布的模块，或按全名读取
已声明的外部依赖。上下文在工厂返回后失效，运行时回调应捕获查询结果。

## 公开位置与局部失败

提供方用 `provides.slots` 声明本地名和主版本，再在自己的入选 Widget 中放置完整同名的
`SlotWrap`。发现阶段只检查静态子节点和普通贡献的入选结果，不调用 builder 或工厂。
受限额、待定相对位置或动态 builder 影响的祖先路径排除在回退之外。自定义 builder 只在
`forwards_children = true` 时承诺保留入选子项。由 builder 生成的新位置只做普通组合，
延迟工厂生成的叶子不再提供本轮公开位置。重复挂载、归属冲突和包含环均诊断。

`SlotSpec` 的 `groups` 是有序组名数组，省略 `default_group` 取首组。`anchors` 为默认
Widget 下标到内置名称的映射，避开 `ext.` 和 `user.`。`require_name` 要求具名，
`normalize_options` 只接收并返回专用选项 `extra` 的副本，`validate` 检查控件和选项。
各组独立排序，拼接后执行 `append_limit`。`entry_builder(entries, opts)` 替代追加 builder，
用 `entries.count` 和 `entries[i]` 读取只读条目（`id, scope_id, name, sequence, priority,
pos, group, opts, widget`）。普通 builder 收到同序 Widget 数组。隐藏或移动由消费方在
此后按完整 ID 处理，不会触发另一次目标选择。

扩展 builder 异常或结果非法只移除对应分支。合法空返回同样清空可选字段、压紧数组；
必需子项在 SlotSpec 指定 `empty_widget` 替代物。应用 builder 失败、根为空或仍有 SlotWrap
时宿主报告失败并保留已挂载根。

## 宿主包与订阅

`MpDefine` 使用 `MpDefineOptions.player_store` 提供的 `PlayerStore`，省略时新建 Store。
受保护的 `player` 包沿用播放器声明的类对象，保留 `PlayerIcons.spec`、`glyph_name` 和
`icon` 入口。`get_snapshot()` 读取当前只读快照，`on_update(callback)` 返回更新订阅句柄。
[播放器导出](../../../player/src/components.lua) · [状态传播](PLAYER_STATE.md#当前状态传播)

`mp.on_message(cb)` 每个 Scope 同时只允许一份接收器，按就绪通知返回的地址
`elxosc-ext-<编码后的 Scope>` 定向发送，例如 `script-message-to elxosc elxosc-ext-tools refresh`。
旧裸名地址不再安装。`mp.emit(...)` 向外广播 `elxosc-event-<编码后的 Scope>`。
同名宿主指令（如 `elxosc-settings`）独立保留。释放只注销所属注册，旧句柄不会影响接替者。
同一脚本中的宿主实例共享扩展地址归属；`elxosc-ext-` 专供 Define，其他宿主接线不得使用。
属性和事件按每次登记单独包装回调。失败尝试遗留的 facade 不能继续登记订阅；成功提交的
扩展可在运行期登记属性、事件、播放器和配置订阅，直至宿主退出。
`mp` facade 也提供 `commandv(...)` 与
`logger`（`mp.msg`）。`mp.on_prop`、`mp.on_event`、scope `on_message` 和
`player.on_update` 返回可幂等释放的句柄。`MpDefine:shutdown()` 清理宿主持有的句柄，
扩展和 State 在各自的 dispose 阶段释放自身持有的订阅。数据更新沿状态管线分发，内容登记
限于初始化阶段。[宿主实现](../../../host/mpv_define.lua) ·
[`elxosc.host.PlayerPackage` 与 `elxosc.host.MpPackage` 类型提示](../../../meta/README.md)
