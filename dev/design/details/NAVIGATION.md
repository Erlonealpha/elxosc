# Overlay 与逻辑导航

本页记录单个 Widget 运行时内的 Entry、Route 与结果生命周期。[装配与宿主呈现](../PLAYER.md#逻辑-overlay-与未来-host-layers)

## OverlayEntry 与 Theatre

`Overlay`/`Theatre` 是同一个 class object，不是第二套 runtime。一个 Entry 和它的
内容 subtree 只有一个 owner，builder 在 `OverlayEntryMountState` 的 mounted context 中
调用。Entries 按插入顺序生成单一 Stack：

- `visible` 决定自身是否参与绘制和输入；
- 顶部可见 `opaque` entry 使下方 entry `occluded`；
- `maintain_state = true` 时下方/隐藏内容保留 State，通过 `Offstage` 禁止 paint、命中和
  pointer regions；
- `maintain_state = false` 时内容从 child list 移除，并在下一次 build flush 中正常 unmount；
- `OverlayState` 发布 generation-stamped plan，分别记录 visible、occluded、paint、input
  和 mounted 状态；
- `remove()`、visibility/opaque/maintain_state 变化和 `mark_needs_build()` 都通过
  OverlayState 的唯一 authoritative entry list 驱动 reconciliation。

## Tooltip 浮层

Tooltip 的状态、文本服务和指针回调由锚点持有。最近的 Overlay 管理浮层绘制。在来源 Entry 后、下一 Entry 前绘制，来自同一 Entry 的浮层按显示顺序叠放。坐标沿锚点的绘制变换映射至目标 Overlay，裁剪使用目标范围。浮层透传指针，原锚点继续参与 hover 和 capture。独立挂载且没有 Overlay 的组件沿用就地绘制。

同一 App 的 hover 选中命中路径上首个可显示的提示，切换时取消旧请求并执行离开清理。手动显示独立，`TooltipState:ensure_tooltip_visible()` 可显式显示。`Tooltip.dismiss_all_tooltips(context)` 跨该 App 的 Overlay 关闭显示项和取消待显示项，返回是否处理了项目。被关闭的锚点在当前 hover 内维持关闭，离开后重新进入或显式显示可恢复。可选 `show_delay` 以秒为单位，在有 Scheduler 时由帧时钟推进。

## 逻辑导航

`Navigator` 在当前运行时内持有一个 Theatre，用 `NavigatorScope` 提供对导航 State 的访问。
`Page` 是不可变的 key、class 和 builder 描述，builder 在 route entry 挂载后执行。`Route` 持有 entry、
状态和 `RouteResult`。相同 Page class 和 key 复用 Route 与内容 Element，变更 class
或 key 创建 Route，重复 key 被拒绝。

`push` 追加 Page，`set_pages` 替换并协调 Page 序列。`pop(value)` 先移除当前 Page，
在 build flush 卸载 entries 后依次执行 `on_pop`、完成一次 result、执行 `on_dispose`。
只有根页面或空栈时 `pop` 返回 `false`，宿主将无其他处理目标的 ESC 留给 mpv。
`PopupPage` 生成一对 barrier/content entries。可关闭的 `ModalBarrier` 触发 pop，
否则只消费所属区域的输入。宿主负责 ESC 接线，焦点遍历、restoration 等能力见路线图。
[导航实现](../../../lib/src/widgets/navigation.lua) · [导航回归](../../../test/test_navigation.lua) ·
[输入接线](../INPUT.md#输入-section-分区) · [路线图](../ROADMAP.md#逻辑页面与-host-layers)

## 完成通知

Overlay/Route 的完成通知通过 `BuildOwner:after_finalize()` 在子树 dispose 和锁释放后
执行，顺序为内容 State 清理 → Page.on_pop → result listeners → Page.on_dispose。
结果监听器可更新仍存活的 State；WidgetTree 在 layout 前处理这轮新增 dirty。
