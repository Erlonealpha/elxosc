# mpv 输入区域与事件系统

RenderOwner 处理树内命中、分发与 capture。MpInput 将区域与结构化事件接到 mpv。
[输入源码](../../host/mpv_input.lua)

## 输入区域模型

框架在布局、变换与可见性更新后导出 root-space 区域，宿主换算坐标并更新 mouse area。
排版和装饰节点默认保持被动，交互节点声明自己的区域，modal 拦截由输入策略显式定义。
背景和分离区域之间的空隙保留用户绑定。
Tooltip 浮层透传指针，锚点保持原命中范围及捕获。普通 hover 移动复用输入区域快照。
[区域模型与节点策略](details/INPUT_ROUTING.md#输入区域模型)

## 默认双击规则

交互区域通过 section 显式认领 `mbtn_left_dbl`，背景走用户的 `input.conf`。宿主选定
section 时就决定默认绑定，框架保留收到的正常 down/up。
[完整双击规则](details/INPUT_ROUTING.md#默认双击规则) ·
[真实双击用例](../../test/real_host/test_button_input.py)

## 输入 section 分区

普通事件使用 `elxosc-input`，滚轮使用 `elxosc-wheel`，可按区域追加编号。
`elxosc-navigation` 处理 App 当前可消费的 ESC；`elxosc-text-input` 仅在文本输入框获得焦点时按需启用
（在真实宿主通过可重复绑定捕获基础 ASCII 字符、`KP_*` 小键盘键、编辑键、`Ctrl+A`、`ENTER`/`ESC`，释放时不重复触发），失焦或 `shutdown()` 时立即禁用并恢复 mpv 默认快捷键。
[section 与快照生命周期](details/INPUT_ROUTING.md#输入-section-分区)

## 事件模型

PointerEvent 携带根坐标，分发时同时给出目标局部坐标。树内处理结果标记 handled、
capture 和 stop_propagation。框架在捕获期间优先投递到原目标，卸载、根替换或 shutdown
时取消旧序列。`Scrollable` 到达边界时默认消费滚轮（不向上层滚动容器或 mpv 背景透传），
显式开启 `propagate_boundary_wheel = true` 时内层到边才向同轴外层交接；宿主 `MpInput`
在光标位于交互 UI 区域或持有 capture 时临时抑制 `window-dragging`
与 `cursor-autohide`，离开 UI、失焦或 `shutdown` 时精准恢复原值。布局变动后等待真实 move 更新 hover。
键盘事件使用独立 `KeyEvent`（含可选可打印文本字段 `text`）。`RenderOwner:add_pointer_down_listener`
为 `FocusRoot` 提供轻量的点击外部自动失焦通知，不干扰原指针命中与捕获路由。
[分发、capture 和 hover](details/INPUT_ROUTING.md#事件模型) ·
[输入能力缺口](ROADMAP.md#输入与交互)

## 回归要求

区域、事件和 capture 可用离线与 mpv stub 验证。默认绑定和区域透传须经过真实 mpv 的
按键选择和 section 路由。[输入回归](details/INPUT_ROUTING.md#回归要求)
