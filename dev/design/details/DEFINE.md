# Define 协议与 Slot 组装

Define 在初始化期提交扩展贡献。会话与 Slot 组装由 `define/` 实现，mpv 消息和受控订阅由宿主持有。[Define 源码入口](../../../define/README.md) · [宿主接线](../HOST.md#define-与扩展内容)

## 会话与事务

参与者用 `define_start` 登记，提交 `define(scope_id, lua_source)`，再用 `define_end` 结束。
会话在受限环境内执行 payload，每个 `scope_id` 提交首次成功的 payload。语法或执行失败会撤销
该次贡献和包发布，宿主清理该次新建的受控订阅，封存前可用同一 scope 重试。执行失败时
还原 scope 的顶层绑定。已成功的 scope 收到重复 payload 时发出警告并忽略。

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
  `first`、`last`、`before`、`after` 决定实际插入位置。SlotSpec 可限制数量并决定 identity。

贡献、opts 和默认值在收集或组装时复制。组装器根据 SlotSpec、`opts.name` 或
scope 内序号生成 append identity。调用方设置 `opts.key` 会被拒绝，Widget 自身的 key
保留。非法、未知或最终无法解析的贡献被忽略。诊断记录 Slot 和原因，有对应贡献时也记录
scope 和登记顺序。
Define 不提供运行时解绑、scope shutdown、通用根重建或已挂载树回滚。
[组装器](../../../define/src/slot.lua) · [播放器 Slot](../PLAYER.md#播放器-slot)

## 导入与发布

`import(name)` 将成员注入当前 scope，不返回包。`require` 是 `import_as` 的同函数别名，
返回浅复制的顶层包并保留原有数组键及嵌套值、类和函数的身份。`loader(package, scope_id)`
在返回包上运行。扁平导入在 scope 环境运行 loader，随后恢复五个 scope-aware 协议函数
`import`、`import_as`、`require`、`mod`、`bind`。

导入在 payload 内查当前事务可见的注册表。多级名称精确匹配已登记的包，未知包抛出
`ImportError`。例如 `render` 导出 `RenderStack`，`render.stack` 是独立包。
受保护父包也保护其未登记的子名称。扩展可用 `export.new()` 组织来源，须经 `mod`
发布到 ModuleRegistry。[收集器路径和成员身份](MODULE_LOADING.md#模块加载)

## mpv 传输与默认环境

`MpDefine` 通过 script-message 接收 `define_start`、`define` 和 `define_end`。最后一个
starter 结束时可提前 seal，`main.lua` 使用 0.5 秒定时器兜底。开发 Demo 默认启用并
保留一个 starter 至窗口关闭。[Demo](PLAYER_CONTROLS.md#开发-demo)

`host/builtins.lua` 显式选择两个类工厂 `new_widget`、`new_state`，以及
`next`/`pairs`/`ipairs`、`tonumber`/`tostring`、`rawequal`/`rawget`/`rawset`、
`select`/`type`/`unpack`、`pcall`/`xpcall`/`error`、`_VERSION`、`math`、`table`。
`rawlen` 和 `utf8` 取决于运行时。宿主另提供 `print`。`MpDefineOptions.builtins` 替换
默认表，组件与值类型通过包导入。库表按原引用共享，给 scope 名称赋值只影响该 scope。
Lua 标准函数和库只提供列出的项，其他能力由宿主显式提供。

`mpv_define` 将外部 elxlib `std` 登记为受保护的独立包，覆盖 builtins 时仍可显式导入。

## 宿主包与订阅

`MpDefine` 使用 `MpDefineOptions.player_store` 提供的 `PlayerStore`，省略时新建 Store。
受保护的 `player` 包沿用播放器声明的类对象，保留 `PlayerIcons.spec`、`glyph_name` 和
`icon` 入口。`get_snapshot()` 读取当前只读快照，`on_update(callback)` 返回更新订阅句柄。
[播放器导出](../../../player/src/components.lua) · [状态传播](PLAYER_STATE.md#当前状态传播)

`mp` facade 的 `on_message` 和 `emit` 按 scope 接线，也提供 `commandv(...)` 与
`logger`（`mp.msg`）。`mp.on_prop`、`mp.on_event`、scope `on_message` 和
`player.on_update` 返回可幂等释放的句柄。`MpDefine:shutdown()` 清理宿主持有的句柄，
扩展和 State 在各自的 dispose 阶段释放自身持有的订阅。数据更新沿状态管线分发，内容登记
限于初始化阶段。[宿主实现](../../../host/mpv_define.lua) ·
[`elxosc.host.PlayerPackage` 与 `elxosc.host.MpPackage` 类型提示](../../../meta/README.md)
