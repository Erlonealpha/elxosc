# 路线与未实现能力

本文按能力记录当前缺口、依赖和长期方向。现有架构及行为由
[DESIGN.md](DESIGN.md) 和 owning 方向文档说明；实施阶段、分支状态和验收进度由
本地规划承担。以下方向不是已提供的 API，也不表示具体实施顺序。

## 文本布局与质量

当前ASS单行布局已有注入式宿主定位跨度、环境替换和有界缓存，离线/不可靠结果退估算。
Tooltip已在局部prepare阶段测量，播放器内容盒与hitbox在预分配区域内收缩；
整行跨度不等于逻辑advance或ink bounds，复杂script的独立字体参考仍未提供。

有限多行已有保留空白/原文范围的断行、max_lines/ellipsis和逻辑行高逐行定位。
后续文本能力包括baseline/ascent/descent、完整Unicode分段/断行、
fallback 与复杂 script 边界。Tooltip 和播放器标题/时间/metadata 的布局应复用文本
合同；不能用 ASS 图像矩形包装出未经验证的精确文字度量。相关边界见
[RENDERING.md](RENDERING.md) 和 [HOST.md](HOST.md#通用-ass-测量)。

## 标准控件和扩展开发

共享稀疏主题、按钮 family（含 `FilledButton`）、`Divider`/`VerticalDivider`、`Card`、`Badge`、
`ListTile`、`Checkbox`/`Switch` 及行组合、`OverflowBar`、`Collapsible`、锚点弹出原语（`Popover` / `AnchoredPosition`）、
单焦点 + 单行基础 ASCII `TextField`、`Dropdown`、`SegmentedButton`、轨道悬停预览 `Slider`、短内容 `Dialog`/`AlertDialog`
及有限视口滚动体系（`ScrollController`、`Scrollable`、`SingleChildScrollView`、`RawScrollbar`/`Scrollbar`、`ListView.builder`）已提供；
基础机制归 widgets/render，视觉默认和主题归 Material，媒体语义归 player。

后续面向播放器演进的二期控件需先补齐对应底层合同：
- 右键菜单 / `MenuAnchor` / 多级子菜单：在 `Popover` 底座之上仍需补齐嵌套弹出生命周期、多级悬停意图与输入竞争合同。
- `TextField` 的 CJK IME / 系统剪贴板 / 多行编辑、通用 `Image`、`Radio`/分组与完整 Tab 遍历留作独立后续计划。

扩展应直接复用公开组件和按用途读取的主题，避免复制 Main 的布局与私有 State。
新增控件依赖明确的文本布局、输入状态、焦点或滚动能力时，先建立底层合同；不把
示例 UI 当作通用运行时能力。公共 API 说明、示例和编辑器类型提示应从 owning source
及明确 catalog 组织，meta 验证与运行时验证分别进行。

## 输入与交互

结构化 pointer path、独立 `KeyEvent`（含基础 `text`）、轻量单焦点管理（`FocusManager` / `FocusRoot`）与
按需文本输入 section（`elxosc-text-input`）已提供；完整 Tab 遍历、宿主 IME/剪贴板集成、可靠 modifier、
Gesture arena 和完整 modal key policy 仍需设计。

输入能力扩展必须保持区域空隙和背景透传、section 事前 claim、多按钮 capture、
卸载 cancel 与旧 up 清理，以及真实 move 才重新命中的规则。多 surface 输入还依赖
独立 host layer 所有权；目标宿主的优先级和坐标行为需要真实进程回归。见
[INPUT.md](INPUT.md)。

## 渲染性能

当前支持按尺寸依赖自动隔离布局，以及在单 Canvas 内按顺序合成独立绘制层。
公开 Picture/Layer 和已编码片段缓存仍待实现。优化先定义布局、文本、样式、transform、clip 和输入失效，再用同环境 benchmark
及逐事件输出等价验证。动画控制器只提供时间和值，目标 setter 决定 dirty 类别。

播放器高刷新率更新的 build/layout/input regions 成本需要按真实播放场景评估，优先
收窄 Provider 依赖和复用稳定控件、callback、style，使连续进度只失效必要节点。
不能仅从静态子树重放或暂停场景推断播放性能，也不能由目录重组承诺 240 Hz 改善。
大列表虚拟化依赖独立滚动、布局和生命周期合同。

## 播放器和配置

默认 Main、AutoHide、thumbfast、扩展按钮、最小 Page/Popup、独立三层配置系统（含范围级多后端存储路由、
`mpv.conf`/`mpvnet.conf` 顶层安全读写与 Define `config.use_storage`）、`Scrollable`/`Scrollbar`/`ListView`
有限视口滚动、内置 `core.*`/`player.*` 全量配置热更新、两栏滚动设置面板（含 `TextField`/`Dropdown`/`SegmentedButton`/`Collapsible`）
以及底部右侧通用快捷扩展弹出栏（`player.controls.extension_popup`）均已提供。Main 的完整和精简预设
共用[流式外壳](details/PLAYER_CONTROLS.md#外壳与填充)。后续播放器方向包括统一主题、右键菜单（`MenuAnchor`）
与播放列表界面、字幕 `sub-pos` 避让及全局快捷键兼容。新产品与第三方 UI 集成应明确 capability、资源所有权和人工审阅范围。

当前数据更新已有 snapshot/Store/Provider/State 链路与内部高频只读通道（`progress`、`timeline`）；
是否将命名只读通道公开给 Define 扩展以及在 IME、`MenuAnchor` 落地后进一步增强设置面板的
中文输入与多级菜单体验仍为后续方向，
需复用现有状态管线。配置或 API 数据更新不重新执行扩展源码、不重复注册资源，也不是新的
Widget 内容入口。见 [PLAYER.md](PLAYER.md)。

## 逻辑页面与 host layers

现有 Navigator/Route 运行在同一 Theatre。完整 focus、restoration、Hero、复杂 transition、
nested Navigator 状态恢复和 browser parser 尚未支持。新增声明式页面入口需要明确定义
初始化贡献、运行时 State 与冲突诊断各自的职责。

由一个 App 管理多个生产 overlay 仍是未来能力。每个命名 layer 需要定义独立 root、
RenderOwner、Canvas、presenter、dirty/cache 和可见性，以及创建、更新、删除与资源
清理。每层继续提交当前帧的静态 ASS。更新、清理、分辨率与 z 变化都需明确重试与缓存语义。

视觉顺序可按 z 从低到高排列，相同 z 使用稳定注册顺序。输入可从高到低查找可见且可交互
的层，再进入该层的命中和 capture 契约。passive 层保持背景透传，modal/exclusive 需
显式声明拦截。隐藏或移除层须清理自身的 ASS 输出、mouse area、hover 和 capture。
当前单 presenter 的 `z` 与逻辑 Entry 顺序见
[HOST.md](HOST.md#多层-overlay) 和 [PLAYER.md](PLAYER.md#逻辑-overlay-与未来-host-layers)。

## 明确非目标

- 不用 ASS `\move`/`\t` 替代 FrameClock 静态输出。
- 不把旋转、倾斜、零/负 scale 或任意仿射约束静默近似为轴向缩放。
- 不把 Define 变成运行时树管理器，不新增第二条扩展内容入口。
- 配置/API 热更新不默认扩展为 Lua 源码或模块重载。
- 不把 `overlay.z` 当作 Widget、页面或 Define priority。
- 不在框架、player 或 define 中引入 `mp`。
- 不以动态整合表、`any` 或宽泛 `string` 绕过类型和 identity 契约。

进入实现前，更新对应 owning 方向的公共合同、模块 README 和必要行为回归；技术
探索和实施清单留在规划材料，不倒写成当前支持能力。
