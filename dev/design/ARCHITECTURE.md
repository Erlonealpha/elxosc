# 架构与模块边界

## 分区

| 目录 | 职责 |
| --- | --- |
| `lib/src/foundation/`、`painting/`、`text/`、`layout/` | 几何和值对象、Canvas 与文本契约、约束代数 |
| `lib/src/render/`、`widgets/`、`material/` | 渲染树、声明式组件与生命周期、带样式的控件 |
| `lib/src/scheduler/`、`animation/`、`backends/` | 帧时钟、动画、ASS 与记录后端 |
| `config/` | 三层配置系统（核心数据/管理层零 `mp`/零 UI，用户层绑定与元数据构建原语） |
| `define/` | 初始化协议、模块注册和 Slot 组装 |
| `player/` | 媒体状态、动作和默认应用 |
| `host/`、`main.lua` | mpv 适配和生产入口 |

模块 README 提供源码入口。基础值使用 `elxlibs.dataclass`，Widget 和运行时使用
`std.class`。[基础值](../../lib/src/foundation/README.md) · [框架入口](../../lib/README.md)

## 依赖规则

箭头从调用者指向它使用的层。

```text
painting / text / layout → foundation
render → foundation / painting / text / layout
widgets → render / layout / text / scheduler
material → widgets / render
animation → foundation / scheduler
backends → painting / text
config (core: schema / backend / registry / store) → elxlibs.std
config (user: scope / settings) → config core / widgets / material
define → framework
player → framework / Define Slot
host → framework / config / player / Define
main.lua → host / config / player
```

`lib/` 独立于 config、player、Define 和宿主。`config/` 核心数据与管理层独立于
`lib/`、`player/`、`define/` 与 `mp`。只有 `host/`、`main.lua` 和 `elxlib_load.lua`
可以加载 `mp`。宿主通过 Canvas、TextLayout、FrameClock 和输入值对象接入框架。
基础 widgets 独立于 Material。Material 重导出基础控件并提供视觉默认，数值控件的
render 实现接收显式配置。

### 模块加载

源码使用裸点分路径，collector 和直接模块保持类身份。兼容拼写由 loader 归一到同一模块。
[模块加载](details/MODULE_LOADING.md#模块加载) · [迁移对照](details/MODULE_LOADING.md#迁移入口对照) ·
[类型命名](../../codestyle.md#类型命名)

### 静态导出与 catalog

各层声明自己的包，宿主合并 catalog 并提供受控 facade。
[静态导出规则](details/MODULE_LOADING.md#静态导出与-catalog) · [扩展导入](details/DEFINE.md#导入与发布)

## 三棵树的职责

Widget 描述界面，Element 管挂载、State、依赖和复用，RenderObject 持有布局、绘制和命中
状态。一个 `WidgetsBinding` 可以 attach 多棵树，各树持有独立的 BuildOwner 和
PipelineOwner。[Widget 运行时](details/WIDGET_RUNTIME.md)

## 运行时管线

```text
帧时钟 → 动画回调 → rebuild / finalize → layout / prepare → 输入区域 → 绘制 → 呈现
```

生产 App 先挂载默认描述，Define 封存后装配贡献并更新同一运行时的根。
`DefaultApp` 组合逻辑 Entry，宿主持有生产 Canvas 和 presenter。
[应用构成](PLAYER.md#应用构成) · [渲染管线](details/RENDER_PIPELINE.md) · [宿主](HOST.md)

## 扩展原则

在拥有行为的层扩展契约。布局语义先进入 render，再提供 Widget 包装。绘制后端实现
painting/text 契约。宿主服务通过 host 或 Define 模块提供，配置与 API 数据通过
Snapshot、State、Provider 或明确的 RenderObject setter 更新。
