# mpv 宿主与 Define 协议

本文负责 mpv 边界、帧循环、ASS presenter、输入接线以及初始化期 Define。

## 当前组织

host 将框架、播放器和 Define 接到 mpv。通用 App 的职责是帧循环、输入和呈现，媒体订阅
由播放器适配器持有。[分层与依赖](ARCHITECTURE.md#依赖规则)

## 接线与资源所有权

框架/player/Define 的所有权见 [架构](ARCHITECTURE.md)。
`host.mpv_app` 持有通用帧、树、输入、presenter 和显示资源。`host.mpv_player_app`
管理默认媒体观察、Theme/PlayerScope/HostActions 与 activity 路由。
通用 App 不默认订阅媒体属性或识别播放器 State methods。每个 context/adapter/timer
只有一个 disposer owner，正常/异常 shutdown 都清理；Main 的 hover/捕获和 resize 行为保持。

`host.package_catalog.collect()` 合并 framework、player 和 Define 的静态 catalog。
`host/mpv_define.lua` 注册受保护的包并装配 scoped mp/player facade。
[模块加载与导出](ARCHITECTURE.md#依赖规则) · [导入与发布](#导入与发布)

## 宿主边界

只有 `host/`、`main.lua` 和 `elxlib_load.lua` 可以加载 `mp`。核心通过以下契约
保持可测试和可复用：

- `Canvas`：输出绘制原语；当前由 `AssCanvas` 和 `RecordCanvas` 实现。
- `TextLayout`：提供后端文本测量；AssTextLayout使用注入的宿主跨度及显式估算回退。
- `FrameClock`：请求并触发帧；mpv 实现按显示刷新率限流。
- 输入值对象：宿主把鼠标/按键转换为 `PointerEvent` 和局部坐标。

## App 帧循环

App拥有独立的隐藏AssMeasure session，按实际正OSD尺寸创建，不能借Presenter ID。
osd-font/尺寸变化及显式refresh_text_layout替换session、布局器和TextLayoutScope
generation，释放旧ID；无有效viewport保持离线估算。默认字体显式传入测绘编码。
native故障不在每帧重试，环境变化或显式刷新恢复；shutdown及部分初始化失败释放
自有测量资源。删除失败保留待清理session，显式刷新/再次shutdown可以重试。
删除持续失败时不继续创建ID，使用估算直到清理成功，资源保留量保持有界。

`host.mpv_app.App` 是唯一的 host lifecycle owner。它获取共享的 `WidgetsBinding`
composition，再为自己的 tree 创建独立 PipelineOwner/BuildOwner、Scheduler、AssCanvas
和 AssPresenter；`host.mpv_primitives` 只提供 App 拥有的 mpv-backed `FrameClock` 与
presenter 适配器：

```text
mp property / input / dirty callback
    → schedule_frame (coalesced + refresh-rate limited)
    → transient ticker/controller callbacks
    → flush Widget rebuilds
    → PipelineOwner layout and prepare
    → update input regions
    → paint and present on paint-dirty frames
    → AssPresenter updates the overlay when data or resolution changes
```

通用 App 将内容根包在 `WidgetsApp` 中，注入 `DisplaySnapshot` 和默认文字样式。
PlayerHostApp 明确注入 Theme/PlayerTheme、PlayerScope 和 HostActionsScope。显示尺寸变化只替换 immutable snapshot 并沿正常 Widget/
Inherited dirty 管线更新，不把 `mp` 传入 framework。默认 mpv actions 由
`host/mpv_actions.lua` 实现为受控 `cycle`/`seek`/`quit` 命令。

根 viewport 使用 mpv OSD 的紧尺寸。presenter 设置 `res_x/res_y`，使逻辑像素和
ASS 坐标一致；不要让 render 层读取 overlay 字符串来做布局。

## 输入

`MpInput` 通过 RenderOwner、viewport getter 和 activity、frame、按键回调接入 App。
RenderOwner 提供命中与 capture，MpInput 将区域与事件适配到 mpv 的 section 和 mouse area。
输入行为变化由 mpv stub 与真实宿主 fixture 覆盖。
[区域与默认绑定](INPUT.md#输入区域模型) · [输入回归](INPUT.md#回归要求)

## Define 与扩展内容

Define 是扩展内容进入播放器的唯一入口。会话与组装由 `define/` 实现，mpv 消息和外部
资源由宿主管理。[Define 源码入口](../../define/README.md)

### 会话与事务

参与者用 `define_start` 登记，提交 `define(scope_id, lua_source)`，再用 `define_end` 结束。
会话在受限环境内执行 payload，每个 `scope_id` 提交首次成功的 payload。语法或执行失败会撤销
该次贡献和包发布，宿主清理该次新建的受控订阅，封存前可用同一 scope 重试。执行失败时
还原 scope 的顶层绑定。已成功的 scope 收到重复 payload 时发出警告并忽略。

生产入口先挂载默认界面。封存后，宿主以 `CompositionAssembler` 组装一次贡献，用新的
Widget 描述更新同一 App 的根。Binding 管挂载、更新与卸载。Define 的内容登记和组装限于
初始化期，运行时由扩展自己的 State、消息、页面和受控数据接口驱动。
[启动入口](../../main.lua) · [会话回归](../../test/test_define.lua)

### 插槽与贡献顺序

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
[组装器](../../define/src/slot.lua) · [播放器 Slot](PLAYER.md#播放器-slot)

### 导入与发布

`import(name)` 将成员注入当前 scope，不返回包。`require` 是 `import_as` 的同函数别名，
返回浅复制的顶层包并保留原有数组键及嵌套值、类和函数的身份。`loader(package, scope_id)`
在返回包上运行。扁平导入在 scope 环境运行 loader，随后恢复五个 scope-aware 协议函数
`import`、`import_as`、`require`、`mod`、`bind`。

导入在 payload 内查当前事务可见的注册表。多级名称精确匹配已登记的包，未知包抛出
`ImportError`。例如 `render` 导出 `RenderStack`，`render.stack` 是独立包。
受保护父包也保护其未登记的子名称。扩展可用 `export.new()` 组织来源，须经 `mod`
发布到 ModuleRegistry。收集器的运行时路径和成员身份见 [架构](ARCHITECTURE.md#依赖规则)。

### mpv 传输与默认环境

`MpDefine` 通过 script-message 接收 `define_start`、`define` 和 `define_end`。最后一个
starter 结束时可提前 seal，`main.lua` 使用 0.5 秒定时器兜底。开发 Demo 默认启用并
保留一个 starter 至窗口关闭。[Demo](PLAYER.md#开发-demo)

`host/builtins.lua` 显式选择两个类工厂 `new_widget`、`new_state`，以及
`next`/`pairs`/`ipairs`、`tonumber`/`tostring`、`rawequal`/`rawget`/`rawset`、
`select`/`type`/`unpack`、`pcall`/`xpcall`/`error`、`_VERSION`、`math`、`table`。
`rawlen` 和 `utf8` 取决于运行时。宿主另提供 `print`。`MpDefineOptions.builtins` 替换
默认表，组件与值类型通过包导入。库表按原引用共享，给 scope 名称赋值只影响该 scope。
Lua 标准函数和库只提供列出的项，其他能力由宿主显式提供。

`mpv_define` 将外部 elxlib `std` 登记为受保护的独立包，覆盖 builtins 时仍可显式导入。
`mp` facade 的 `on_message` 和 `emit` 按 scope 接线，也提供 `commandv(...)` 与
`logger`（`mp.msg`）。宿主持有其受控订阅，扩展释放自身持有的句柄。
[配置与订阅](#配置api-热更新)

## 扩展编辑器入口

`elxosc.meta.Builtins` 和包声明供扩展编辑器使用，运行时继续使用当前 scope 的协议函数。
[加载方法与类型提示](../../meta/README.md)

## 宿主变更规则

### 通用 ASS 测量

`host.ass_measure.AssMeasure({res_x, res_y})` 是通用宿主工具；App管理文本测量实例，工具
可显式创建独立实例。Widget仅消费注入的TextLayout。分辨率在初始化验证并向下取整一次，必须为有限正数且取整后至少为 1；
实例持有一个 mpv allocator-owned 隐藏 compute_bounds overlay，分辨率固定。它不使用
生产 presenter 的 overlay ID，也不把结果写回 TextLayout/RenderObject。

`measure(data)` 接受已编码的静态 ASS 字符串，直接返回原生 `{x0,y0,x1,y1}` 表；空表
表示空画面。失败返回 `nil, message, kind`，kind 为 `unavailable` 或 `error`。宿主命令
异常被保留；核心只检查输入/返回类型，不扫描可信 payload 或审计每个坐标。生成器和
外部输入边界负责 NUL/ASS 合法性，诊断适配负责数值/矩形审计及报告四态转换。

调用方负责在结束/异常路径 `dispose()`：成功清理返回 true，已清理/无资源返回 false；
清理失败返回 false,error 并保留 ID 供再次 dispose，实例始终关闭，不再接受测量。销毁
释放 payload 引用，移除命令带 data=''，只清理自有 ID。实例不注册 observer、timer 或
shutdown callback。核心没有结果缓存；实际 OSD、默认字体/样式仍影响固定 ASS 坐标的
测量，resize 后需要新结果。同步 Lua 调用没有可抢占的超时。

离线 CLI 复用每种 resolution 的实例，在整个批次结束后统一清理；报告层保留 schema v1、
严格外部输入校验、ok/empty/unavailable/error 和 bounds 转换。清理失败必须报告，不能
将其写成成功批次。CLI 通过 IPC deadline 和自有进程清理处理超时/宿主退出。

工具记录 payload SHA-256、场景版本、OS、mpv/Lua/libass 可得版本和实际 OSD 尺寸；
libass 版本从初始化日志提取，未暴露时明确为空。RecordCanvas 逻辑布局及绘制记录与宿主 bounds 并列，
不将二者强行等同；bounds 不能证明 glyph ink、baseline 或光学中心。字体回退必须在
报告中保留宿主 fontselect 日志。工具 schema、命令和限制见
[tools/README.md](../../tools/README.md)。

宿主服务必须以受控 facade 或明确模块注入，不能把原始 `mp` 暴露给框架层。新增
script-message 或 property API 时，先记录生命周期、错误处理和卸载行为，再添加
mp stub 与真实进程测试。

## 配置/API 热更新

`MpPlayerContext` 校验并映射 mpv 属性，支持合并观察批次和异步 capability adapter。
dispose 时取消属性观察并释放 adapter/timer 句柄。数据替换后的作用域、订阅及重建由
播放器的快照管线处理。[播放器数据更新](PLAYER.md#配置和对外接口热更新)

`MpDefine` 使用传入的或新建的 Store，给受保护的 `player` 包增加 `get_snapshot()`
和 `on_update(callback)`，分别读取只读快照和返回更新订阅句柄。包成员沿用播放器声明的类对象，
`PlayerIcons` 保留 `spec`、`glyph_name`、`icon` 入口。包提示由 `elxosc.host.PlayerPackage`
和 `elxosc.host.MpPackage` 描述。[播放器导出](../../player/src/components.lua) ·
[类型提示](../../meta/README.md)

`mp.on_prop`、`mp.on_event` 和 scope `on_message` 均返回幂等可释放的句柄。
`MpDefine:shutdown()` 清理宿主持有的句柄，State 与扩展在各自的 dispose 阶段清理自己持有
的订阅。宿主数据更新沿状态管线分发，内容登记仍限于初始化阶段。

## 多层 overlay

当前 App 只有一个生产 `AssPresenter`，可配置 `z`，默认值为 2000。
`Overlay`/`Theatre` 的 Entry 在同一逻辑根和同一个 RenderOwner 中参与绘制和输入。
WindowLayer 空根只产生空内容，presenter 仍由 App 持有。

`AssPresenter` 缓存最后一次成功提交的 ASS 与分辨率。提交失败时保留旧缓存，
调用方可重试。清空时提交空 ASS，继续持有 overlay。shutdown 幂等移除它，呈现就此结束。

`overlay.z` 作用于宿主呈现。逻辑 `OverlayEntry` 的顺序由 Widget 树决定。由一个 App 管理
多套生产 Canvas/presenter 及跨 surface 输入属于未来能力。
[ROADMAP.md](ROADMAP.md#逻辑页面与-host-layers)
