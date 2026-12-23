# Widget、Element 与控件

基础组件归 widgets，主题和带样式的控件归 Material。媒体行为归 player，初始化贡献归
Define。[架构分区](ARCHITECTURE.md#分区)

## Widget 不可变

Widget 描述子节点、选项与 key。构造器从调用方选项复制或归一化所需配置，运行时状态通过 State 和
RenderObject 更新。reconciliation 依据 Widget 类型与 key 复用 Element。
[不可变配置与 Key](details/WIDGET_RUNTIME.md#widget-不可变)

## Element 生命周期

Element 管 mount、rebuild、unmount、State 和 Inherited 依赖。`set_state()` 调度
rebuild，`dispose()` 负责释放运行时资源。各棵 WidgetTree 独立持有 BuildOwner 和
PipelineOwner，共用 WidgetsBinding composition。
[构建阶段、Builder 与清理](details/WIDGET_RUNTIME.md#element-生命周期)

## 控件层

子树语言由 Localizations 提供，通用文案归 Material。[语言环境与回归要求](details/LOCALIZATION.md)

基础 widgets 提供布局（含 `OverflowBar`）、有限视口滚动与惰性虚拟化列表（`ScrollController`、
`Scrollable`、`Viewport`、`SingleChildScrollView`、`RawScrollbar`、`ListView` / `ListView.builder` /
`ListView.separated`）、通用折叠容器（`Collapsible`）、单焦点管理（`FocusNode`、`FocusManager`、
`FocusScope`、`FocusRoot`）、基础单行文本编辑（`EditableText`、`TextEditingController`，含活跃态光标动画与可选非活跃光标）、
锚点弹出层（`AnchoredPosition`、`PopoverController`、`Popover`）、
文本、绘制、手势和通用 Tooltip。Material 提供
共享稀疏主题、按钮 family（含 `FilledButton`）、`Divider`/`VerticalDivider`、`Card`、`Badge`、
`ListTile`、`Checkbox`/`Switch` 及行组合、`Dialog`/`AlertDialog`/`show_dialog`、`Scrollbar`
（`ScrollbarThemeData`）、Material 装饰层单行文本输入（`TextField`、`TextFieldThemeData`，复用 `widgets.EditableText`）、
下拉选择（`Dropdown`、`DropdownThemeData`）、滑块式分段单选（`SegmentedButton`、`SegmentedButtonThemeData`），
以及带样式的 `Slider`（收敛轨道命中与圆点局部 Hover、无刻度点设计、轨道上方单倒三角 Hover 指示与离散吸附 `snap_hover_to_divisions` 及居中数值气泡）、`LinearProgressIndicator` 和 `MaterialTooltip`。
所有过渡动效均基于 `AnimationController` 驱动并在静止后归零空转。
渲染层接收显式视觉配置并负责输入和
dirty 分类。
[控件契约](details/WIDGET_CONTROLS.md) · [文本消费者](details/TEXT_LAYOUT.md#widget-消费者与局部准备)

## 绑定和插槽

`WidgetTree` 接收已装配的 Widget 描述。Slot 的来源、冲突与顺序由 Define 处理。
[Slot 组装](details/DEFINE.md#插槽与贡献顺序)

## OverlayEntry 与 Theatre

Tooltip 与 `Popover` 均从锚点查找最近的 Overlay，浮层在来源 Entry 后独立绘制。`Popover` 借助
`RenderAnchoredPosition` 自动完成视口边缘翻转、边缘钳制与 `LayoutScaleBox` 缩放继承，支持
`click`/`hover`/`manual`/`hover_and_click`、打开/关闭延时与 hover 桥接、同组互斥、外部按下并抬起
关闭、浮层面板阻断底层点击/Hover 透传、与可点击子控件协同触发以及 `ESC` 关闭。一个 App 内的鼠标 hover 提示互斥，`Tooltip.dismiss_all_tooltips(context)` 可关闭显示项并取消待显示项。[浮层合同](details/NAVIGATION.md#tooltip-浮层)

Overlay 与 Theatre 共用同一类对象。Entry 的可见性、遮挡和 `maintain_state` 决定
挂载、绘制与输入资格。[Entry 生命周期](details/NAVIGATION.md#overlayentry-与-theatre)

## 逻辑导航

Navigator 在同一 Theatre 管理 Page、Route 和 Popup 的 barrier 与内容。Route 的结果在
Entry 卸载后交付。[导航与完成通知](details/NAVIGATION.md#逻辑导航)

## BuildContext、Provider 与播放器状态

监听式查询仅在 build 和依赖更新时使用。非监听式查询只读取已挂载、未进入 dispose 的
context。框架按精确运行时类型查找最近 Provider。
[查询契约](details/WIDGET_RUNTIME.md#buildcontextprovider-与播放器状态) ·
[播放器快照](details/PLAYER_STATE.md#当前状态传播)

## 新控件检查表

- 在所属层声明类型与构造选项，保持配置不可变。
- 将副作用放进事件或 State 生命周期，由 RenderObject setter 分类失效。
- 补公共入口、模块 README、行为测试和 direct/collector 身份检查。
- 通过回调、State 或 Define 包注入所需宿主服务。
