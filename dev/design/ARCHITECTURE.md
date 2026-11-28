# 架构与模块边界

本文说明各层的所有权、依赖和运行时接线。新增能力从拥有该语义的层扩展契约。

## 当前组织

框架位于 `lib/src/`。`player/` 拥有媒体领域，`define/` 拥有初始化协议，`host/`
持有宿主资源。播放器服务由宿主的播放器适配器显式接线。

基础几何值、Color、Constraints、Paint、TextPaint 与 Paragraph 使用 `elxlibs.dataclass`，
以直接可变字段、共享方法和缓存构造器保存值。Widget 与运行时层级使用 `std.class`。
Define 组装保留已识别值对象的身份并复制普通配置，播放器快照有自己的复制与回收语义。
[基础值](../../lib/src/foundation/README.md) · [绘制值](../../lib/src/painting/README.md) ·
[文本值](../../lib/src/text/README.md) · [播放器快照](PLAYER.md#当前状态传播)

## 分区

| 分区 | 所有权 | 主要入口 |
| --- | --- | --- |
| `lib/src/foundation/` | 无宿主值类型和数学 | `geometry`, `color`, `anchor`, `transform`, `pointer_event`, `key_event` |
| `lib/src/painting/` | 绘制契约和值对象 | `Canvas`, `Paint`, `Path`, `TextPaint` |
| `lib/src/text/` | 文本意图和布局结果 | `TextStyle`, `Paragraph`, `TextLayout` |
| `lib/src/layout/` | 约束代数 | `Constraints` |
| `lib/src/render/` | 持久化渲染树 | `RenderObject`, `PipelineOwner`/`RenderOwner` 及 RenderBox |
| `lib/src/animation/` | 值插值和控制器 | `Curve`, `Tween`, `AnimationController` |
| `lib/src/scheduler/` | 帧阶段和时钟契约 | `FrameClock`, `Scheduler`, `Ticker` |
| `lib/src/widgets/` | 声明式 UI、生命周期和无设计默认的基础组件 | `Widget`, `Element`, `State`, `WidgetsBinding`, `Provider` |
| `lib/src/material/` | Theme 和有样式控件 | `Theme`, `ButtonBase`, `Slider`, `LinearProgressIndicator` |
| `lib/src/backends/` | 契约的具体输出 | `AssCanvas`, `AssTextLayout`, `RecordCanvas` |
| `define/` | 初始化协议、DSL 和 Slot | `DefineSession`, `ModuleRegistry`, `CompositionAssembler` |
| `player/` | 媒体状态、动作、默认 shell、Timeline、AutoHide | `PlayerStore`, `PlayerApp`, `DefaultApp`, `Main` |
| `host/` | mpv 接线 | `App`, `MpFrameClock`, `MpInput`, `MpDefine` |

## 依赖规则

箭头从调用者指向它使用的层，图中列出主要依赖。

```text
painting / text / layout → foundation
render → foundation / painting / text / layout
widgets → render / layout / text / scheduler
material → widgets / render
animation → foundation / scheduler
backends → painting / text
define → framework
player → framework / Define Slot
host → framework / player / Define
main.lua → host / player
```

`render` 不认识 Widget，`widgets` 不认识 mpv，`backends` 不读取 mpv 状态。宿主只
通过 `Canvas`、`TextLayout`、`FrameClock` 和输入值对象进入核心。所有模块使用裸
模块名并避免 require cycle；聚合入口必须返回直接模块导出的同一对象。

只有 `host/`、`main.lua` 和 `elxlib_load.lua` 可以加载 `mp`。`lib/` 独立于 host、
player 与 Define，基础 widgets 也独立于 Material。Material 重导出基础 widgets，
为控件提供视觉默认，数值控件的 render 实现接收显式配置。

### 模块加载

框架源码统一位于 `lib/src/`。`lib/foundation.lua`、`lib/render.lua` 等每层入口
收集来源成员。`lib/material.lua` 收集框架控件和值类型，扩展默认环境另由宿主选择。

例如 `require('render').RenderStack` 与 `require('src.render.stack').RenderStack`
保持身份。独立源码用 `require 'src.render.stack'` 加载，扩展用 `import_as('render.stack')`。
整合表只公开成员，不附加 `stack` 子模块。
Anchor、Curves 等来源定义的具名值表保持原对象。点分包名表达注册名称，不表示整合表
中的嵌套模块；show/hide 仍只组织来源成员，不影响独立子包可导入性。

`elxlib_load.lua` 与离线入口共享 `lib/module_loader.lua`：`require 'foundation'`
加载公开 collector，`require 'src.foundation.geometry'` 加载源码。
`require 'src/foundation/geometry.lua'` 和显式 `src/widgets/init.lua` 也支持，并映射到
同一 canonical 模块，避免 class 和 Binding singleton 重复。项目代码优先使用点路径。
`src.<layer>.init` 单向转出 collector。播放器与 Define 的源码分别使用
`player.src.*` 和 `define.src.*`，二者不另设裸 `src` 搜索根。
[加载示例](../../lib/README.md) · [扩展导入](HOST.md#导入与发布) · [类型命名](../../codestyle.md#类型命名)

## 框架与应用的所有权

框架的 Widget 基类入口为 `src.widgets.framework`。`player/init.lua` 和 `define/init.lua`
分别提供应用与协议的公共成员。播放器初始化组合可以使用 Define 的 Slot 协议，具体
Slot ID 与行为由播放器定义。[播放器 Slot](PLAYER.md#播放器-slot)

### 静态导出与 catalog

framework、player 和 Define 的 catalog 显式枚举 runtime source、collector、工具和
字体资源。它们使用 `export` 形成 `{ name, exports }`，无需目录扫描或偶然的加载顺序。
`show/hide` 只筛选声明的来源，整套框架仍可通过登记包导入。宿主合并 catalog 并加入
必要的 `loader` 与 facade，包登记和默认 builtins 各自独立。`meta/` 只有编辑器声明。

export 声明浅复制 source 自身字段，忽略元表，支持 string/有限 integer key，保留 false/数组原 key。
show/hide 只对当前来源执行一次；不存在或重复筛选 key 报错。同键同对象/标量可去重，
不同值冲突报错；需要别名时显式构造来源表，整包替换显式声明。get 首次发布目标，
collect 验证全部待发布包后按首次声明顺序发布；失败不发布半成品。重复读取共享 exports
身份，已发布包不可追加或重新筛选。source/metatable 不修改，pairs 次序不保证，包枚举
次序稳定。export 不管理 scope、事务或运行时树。

`require('export')` 提供默认声明上下文；`export.new()` 返回独立上下文，
供每个 collector 和扩展显式使用。上下文的 export/get/collect 是点调用函数；每条
export 返回一次性 show/hide handle，声明其他包不使 handle 失效，替换自身来源后旧
handle 报 RuntimeError。成功发布后释放来源快照，保留普通 exports；collect 每次返回
新 descriptor 容器。render 的同名 normalize helpers 通过显式来源表重命名；Material
只选 Slider/LinearProgressIndicator，完整 helpers 仍可从独立子包导入。
Define collector 输出 sandbox 自身成员
load_chunk/new_env，不再附加 sandbox 子模块；player.PlayerIcons 保留原具名 API。

PaintingBinding/SchedulerBinding/RendererBinding 当前在函数内引用具体 WidgetsBinding，
这是 role 到 concrete composition 的接线，不能因模块命名或分区改变而复制
Binding singleton。

## 迁移入口对照

旧框架中的播放器和 Define 内容按所有权迁出；以下旧路径已删除，没有运行时 fallback。
公开 collector 和精确子包分别加载，不通过整合表中的嵌套字段访问子模块。

| 原 require / 包名 | 当前 require | Define import_as |
| --- | --- | --- |
| `widget`、`widget.widgets` 及其 `basic`/`layout` 整合 | `widgets`；有样式控件用 `material` | `widgets` / `material` |
| `src.widget.widget`、`widget.widget` | `src.widgets.framework` | `widgets.framework` |
| `src.widget.widgets.text` | `src.widgets.text` | `widgets.text` |
| `src.widget.widgets.slider`、`src.widget.widgets.button` | `src.material.slider`、`src.material.button` | `material.slider`、`material.button` |
| `src.widget.ambient` 的 Display/默认文字 | `src.widgets.ambient` | `widgets.ambient` |
| `src.widget.ambient` 的 Theme | `src.material.theme` | `material.theme` |
| `src.widget.player_context`、`player_context` | `player.src.context` | `player.context` |
| `src.widget.actions` | `player.src.actions` | `player.actions` |
| `src.widget.player.timeline`、`src.render.timeline` | `player.src.timeline`、`player.src.render.timeline` | `player.timeline`、`player.render.timeline` |
| `src.widget.visibility` 的 AutoHide | `player.src.auto_hide` | `player.auto_hide` |
| `src.widget.player.theme` | `player.src.theme` | `player.theme` |
| `extension.define`、`extension.modules`、`extension.sandbox` | `define.src.session`、`define.src.modules`、`define.src.sandbox` | `define.session`、`define.modules`、`define.sandbox` |
| `src.widget.dsl`、`src.widget.bind`、`src.widget.slot` | `define.src.dsl`、`define.src.bind`、`define.src.slot` | `define.dsl`、`define.bind`、`define.slot` |
| `src.widget.builder` 的 ContextBuilder | `src.widgets.builder` | `widgets.builder` |
| `src.widget.builder` 的 SlotBuilder/call_slot | `define.src.builder` | `define.builder` |
| `main_layout` | `player.src.composition` | `player.composition` |

Opacity/Offstage/Visibility 留在 `src.widgets.visibility`。当前 canonical source 的
slash/`.lua`/`init` 拼写仍是受支持的同对象 alias；WidgetBinding/WidgetsBinding、
PipelineOwner/RenderOwner 和 Main/PlayerMain 也保留 class identity alias。
它们与已移除的旧目录入口不同。

## 扩展类型提示

运行时模块名与 EmmyLua 类型名各有用途。扩展的包提示来自显式 catalog 和 scoped facade，
加载方式与生成规则由 meta 维护。[类型命名](../../codestyle.md#类型命名) ·
[扩展编辑器入口](../../meta/README.md)

## Flutter runtime 对齐

运行时采用 Flutter-style concrete Binding singleton 加 owner scope 拓扑：

```text
Lua runtime / host isolate
└── WidgetsBinding composition（一个 concrete instance）
    ├── SchedulerBinding role
    ├── RendererBinding role
    ├── PaintingBinding role
    └── attached owner scopes
        ├── BuildOwner → BuildScope → Element tree
        │              └── PipelineOwner → RenderObject tree → Canvas
        └── BuildOwner → BuildScope → Element tree
                       └── PipelineOwner → RenderObject tree → Canvas
```

`BuildOwner` 管 dirty Element、BuildScope、inactive/finalize 和 GlobalKey registry；
`PipelineOwner` 是现有 `RenderOwner` 的规范名称，迁移期两个入口返回同一 class object；
`PaintingContext` 是 RenderObject 到 Canvas 的最小绘制上下文，不是 Layer tree。Binding
composition 只初始化一次；多树通过 `WidgetsBinding:attach()` 复制 BuildOwner、
PipelineOwner 和 root Element，不复制第二套 Binding。

当前生产边界仍是单 logical root、单 `AssCanvas`、单 `AssPresenter` 和单
`osd-overlay`。Layer/compositing、Semantics、multi-view 和 GlobalKey 跨父节点 reparent
不因名称对齐而进入当前 API。

启动时，宿主通过 `WidgetsBinding:attach()` 挂载默认 Widget 描述。Define 封存后，宿主将
Contribution 快照交给 `CompositionAssembler`，再用新的描述更新同一 App 的根 Widget。
扩展贡献先组装后进入运行时，根更新按通常的 reconciliation 规则复用可保留的 Element。
`DefaultApp` 是播放器应用层的 Widget 组合契约，不是第四棵底层运行时树。它把稳定的
Main、Extension 和 WindowLayer 作为同一个 `Theatre` 的逻辑 entries 组装；最终仍由
Widget/Element/RenderObject 三棵树完成挂载和绘制。Define/Slot 是初始化期扩展内容进入
应用的唯一入口，配置/API 热更新只是数据或事件输入，不是新的内容注入通道。

## 三棵树的职责

### Widget tree

Widget 是不可变配置，描述子节点、选项、key 和 id。它不布局、不绘制、不持有跨帧
运行时状态。`StatelessWidget` 从输入构造子树，`StatefulWidget` 将可变状态放到
`State` 中并通过 `set_state` 请求 rebuild。

### Element tree

Element 是 Widget 的挂载实例，负责 mount/update/unmount、State 生命周期、key/type
复用、Inherited 依赖和 RenderObject 连接。相同 Widget 类型和 key 时尽量更新原
Element；结构性变化通过 reconciliation 产生新的子 Element。

### RenderObject tree

RenderObject 是跨帧持久的可变节点，负责 layout、paint、hit test、pointer path 和
dirty propagation。父节点把约束传下去，子节点返回尺寸，父节点写入
`parent_data.offset`。owner 负责 viewport、根节点、布局绘制和输入分发。

### Application composition

`DefaultApp` 组合同一逻辑根下的 Entry。框架解释 Entry 的挂载、绘制和输入资格，
播放器拥有具体 shell 与扩展区域。[播放器应用构成](PLAYER.md#应用构成) ·
[OverlayEntry 生命周期](WIDGETS.md#overlayentry-与-theatre)

### Host owner and overlay layers

当前 `host.mpv_app.App` 是单一 host owner，负责 clock、scheduler、display observers、
input、AssCanvas、AssPresenter 和 shutdown。`MpInput` 通过最小的 RenderOwner/viewport/
callback 接口接入；它不持有整个 App。`MpFrameClock` 和 `AssPresenter` 位于 host primitive
模块，但不创建第二个 runtime owner。

当前生产 presenter 支持 `z`，作用域为宿主呈现顺序。未来多层呈现的独立 root、Canvas、
presenter 与输入策略见 [ROADMAP.md](ROADMAP.md#逻辑页面与-host-layers)。

## 运行时管线

```text
config/API snapshot, State/set_state or host input
    → dirty Element / RenderObject
    → Scheduler frame
    → transient animation callbacks
    → Widget rebuild flush
    → layout and prepare
    → update input regions
    → paint(Canvas) when dirty
    → ASS presenter
```

PlayerStore 位于 player 应用层且不依赖 mpv：宿主只负责将 property/API 数据
校验后替换 Snapshot。`PlayerScope` 将 Store 更新转换为 State dirty，Provider
依赖者再通过既有 BuildOwner 管线 rebuild。

`RelayoutBoundary` 可以在有限双轴 tight 约束下隔离后代的 layout dirty。
`RepaintBoundary` 可以在同一 Canvas 重放未失效的私有绘制命令。
ASS presenter 跳过未变化的最终输出。边界的适用与回退见 [渲染边界](RENDERING.md#布局隔离与绘制重放)。

## 扩展原则

- 新的几何值类型放在 `foundation`，不要把宿主格式写入值类型。
- 新的布局语义放在 `render`，再提供对应 Widget 包装；不要让 Widget 直接修改
  兄弟 RenderObject。
- 新的绘制后端实现 `painting`/`text` 契约，并通过测试验证输出，不要让 render
  读取 ASS 字符串反推布局。
- 新的宿主服务通过 `host` 或 Define module 注入，不能把 `mp` 下沉到核心层。
- 配置/API 热更新先形成不可变 snapshot，再通过 Provider/State 或明确的
  RenderObject setter 进入现有 dirty 管线；不得重新执行扩展源代码。
- DefaultApp 只负责应用组合和扩展边界；Theatre/OverlayEntry 只负责同一逻辑 root 的
  entry 生命周期与 paint/input eligibility，不能把 entry 状态混成 Define priority 系统。
