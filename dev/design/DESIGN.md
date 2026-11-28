# elxosc 设计概览

elxosc 是面向 mpv/mpv.net 的 LuaJIT UI 框架。生产界面由一个逻辑根、一套 Canvas 和
Presenter 以及一个 ASS `osd-overlay` 呈现。离线测试可用 `RecordCanvas` 查看逻辑绘制命令。

## 目录与模块入口

- `lib/` 提供独立于 mpv 的框架。基础 widgets 管声明式 UI，Material 提供主题和有样式控件。
- `player/` 拥有媒体状态、动作与默认播放器。`define/` 拥有初始化扩展协议和 Slot 组装。
- `host/` 适配 mpv 的时钟、输入、属性、消息和呈现。生产入口是 `main.lua`，
  `elxlib_load.lua` 配置模块加载。[分层与依赖](ARCHITECTURE.md#分区)

## 一帧如何更新

Widget 是不可变的界面描述。Element 管理挂载、复用、State 和依赖关系。RenderObject 跨帧
保存布局、绘制和命中状态。`State:set_state()` 请求重建，RenderObject setter 标记 layout
或 paint 失效。布局由父节点下发约束，子节点返回有限尺寸，父节点定位子节点。

```text
时钟与动画 → build → layout / prepare → 更新输入区域 → 按需绘制与提交静态 ASS
```

`WidgetsBinding` 负责挂载和构建。`PipelineOwner` 负责布局、绘制与命中测试。输入适配
和最终呈现由宿主负责。[运行时管线](ARCHITECTURE.md#运行时管线)

## 应用与扩展

`DefaultApp` 在同一 `Theatre` 中组合 Main、Extension 和 WindowLayer。`main.lua` 先挂载
默认界面，Define 封存后装配贡献，再更新同一运行时的根 Widget 描述。扩展内容通过初始化
Slot 进入应用，运行时交互由扩展自身管理，播放器数据通过快照和 Provider 传播。
[应用构成](PLAYER.md#应用构成)

## 按任务查设计

| 任务 | 入口 |
| --- | --- |
| 查分层、依赖或模块加载 | [ARCHITECTURE.md](ARCHITECTURE.md#依赖规则) |
| 查 Widget 生命周期、State 或基本控件 | [Element 与 State](WIDGETS.md#element-生命周期) · [控件层](WIDGETS.md#控件层) |
| 改布局、绘制、文本或变换 | [RENDERING.md](RENDERING.md) |
| 查布局隔离与绘制重放 | [渲染边界](RENDERING.md#布局隔离与绘制重放) |
| 改指针区域、按键分发或 capture | [INPUT.md](INPUT.md) · [默认双击](INPUT.md#默认双击规则) |
| 查 mpv 接线、帧循环或资源归属 | [HOST.md](HOST.md#接线与资源所有权) |
| 查 Define 重试、贡献顺序或生产 Slot | [会话与事务](HOST.md#会话与事务) · [插槽与贡献顺序](HOST.md#插槽与贡献顺序) · [播放器 Slot](PLAYER.md#播放器-slot) |
| 查扩展的包注册、导入和默认环境 | [导入与发布](HOST.md#导入与发布) · [mpv 传输与默认环境](HOST.md#mpv-传输与默认环境) |
| 改播放器布局或状态更新 | [PLAYER.md](PLAYER.md) |
| 选验证范围或运行测试 | [TESTING.md](TESTING.md#测试范围选择) · [test/README.md](../../test/README.md#running) |
| 了解能力缺口 | [ROADMAP.md](ROADMAP.md) |

方向文档维护各自负责的契约，代码和测试可用于核对当前行为。模块 README 提供代码入口，
历史设计见 [old/](old/)。
