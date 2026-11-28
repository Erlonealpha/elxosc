# MPV 播放器应用与扩展页面

本文定义现有 elxosc 框架上的播放器应用层。它不改变基础 Widget/Element/RenderObject
和 Define 的核心不变量，而是记录 `WidgetsApp`、`DefaultApp`、播放器 Main、Extension、
WindowLayer 与同一 logical root 内 OverlayEntry 的组合方式。

## 当前组织

player 拥有媒体状态、动作和默认 UI，Define 拥有初始化贡献协议。通用 App 的媒体接线
由播放器适配器提供。[分层与依赖](ARCHITECTURE.md#依赖规则)

## 播放器所有权

player/ 拥有：PlayerSnapshot/Store/
Provider/Scope/Capability、HostActions/Scope、Main/DefaultApp/WindowLayer、Timeline/
RenderTimeline、AutoHide/Controller/State、PlayerTheme、布局与语义图标映射。
player 领域代码不加载 mp，属性/actions/preview/消息适配继续归 host。基础 framework
widgets/material 不导出这些领域内容，player 公共根导出 state/actions
类型，Main/PlayerMain 保持同一对象；内部 State 不默认展平。

默认应用构造与四个 Slot ID/规则位于 player.src.composition；Slot/Contribution/
Assembler primitive 归 define，只有这部分播放器初始化 composition 需要协议依赖。
通用 WidgetsApp 只负责 display/默认文字/child，上层 player assembly 明确包装设计
Theme、PlayerTheme、PlayerScope 与 HostActionsScope。host player assembly 拥有默认
observer/adapter/context、activity 路由与其清理；通用 App 保持 tree/frame/presenter owner。

AutoHide 的 inactivity/reveal/fade 策略当前属于 player。通用 Tooltip 不读取 AutoHide
祖先，player 可见性适配在 fade 开始立即取消 hover/释放 thumbfast；nested policy、
controller replacement、dispose 和下一次真实 move 恢复预览继续保持。淡出中的 capture
和 fade 完成后的 hidden paint/input eligibility 不改变，preview border 仍使用共享像素坐标。

Timeline 复用框架 RenderSlider 的 numeric/dirty/输入机制，其媒体 cache/chapter/seek
语义归 player。Material 提供基础视觉默认，PlayerTheme 提供播放器的 uniform scale、
tooltip 和按钮样式；入口规则见 [架构](ARCHITECTURE.md)。

## 应用构成

```text
PlayerApp
└── Theme → PlayerTheme → HostActionsScope
    └── WidgetsApp（DisplayScope / DefaultTextStyle）
        └── PlayerScope（宿主提供 Store 时）
            └── DefaultApp
                └── Theatre
                    ├── ExtensionEntry
                    ├── MainEntry → AutoHide → Main
                    └── WindowLayer
```

`DefaultApp` 是可替换的播放器应用根。`Main` 拥有内置 UI，标题栏、窗口控制、底部 metadata、时间线
和播放控制由播放器定义，统一正数 scale 只负责布局外层缩放，控制器内部使用
`PlayerThemeData` 的 root-relative `Stack`/`Positioned` 几何。`ExtensionEntry` 接受受控扩展
内容；未贡献时 `WindowLayer` 为空，应用可以显式提供逻辑页面 owner，不创建额外
presenter/root。空 WindowLayer 返回 `SizedBox.shrink()`。开发 Demo 的 Navigator 由扩展
内容持有。

`AutoHide` 只包裹 MainEntry。淡出完成前仍绘制 Main，保留命中、pointer regions 和当前
capture。完成时通过 `RenderOpacity.hidden` 停止绘制和命中，`maintain_state=false` 时
在后续 build pass 卸载 Main。淡入先恢复 `hidden=false`，再逐帧更新 alpha。Extension 和
WindowLayer 的 State 由各自的 entry 持有。

### 播放器 Slot

| Slot | 操作 | 内容 |
| --- | --- | --- |
| `app.extension` | `set`（默认）、`replace` | Extension 区域的 Widget |
| `app.window_layer` | `set`（默认）、`replace` | WindowLayer 的 Widget，可包含逻辑页面 |
| `player.controls.left` | `append` | 左侧控制按钮 |
| `player.controls.right` | `append` | 右侧控制按钮 |

左右按钮可以来自多个 scope。使用默认位置和优先级时按登记顺序追加，显式顺序遵循
[插槽与贡献顺序](HOST.md#插槽与贡献顺序)。每个按钮占 24×24 逻辑按钮格、45 逻辑像素
步长。左侧从音量控件后向内追加，右侧从置顶按钮左侧向内追加，后续右侧内置控件向左
顺移。空贡献不占空间；组与中央播放控件之间保留 21px，空间不足时隐藏该组。
按钮继承 Main scale、AutoHide 和默认控制器生命周期。贡献内容自己管理运行时行为。
原 `player.controls.extra_right_control` 单按钮入口已移除。

`PlayerControlBar` 拷贝 `children`，负责固定按钮格；`PlayerControlButton` 提供图标、点击
回调与 enabled 状态，复用 Main 的主题、hover/pressed/glow/disabled 样式。直接构造 Main
时可使用 `left_controls`/`right_controls` 传入 PlayerControlBar；默认入口先组装 SlotWrap。
开发 Demo 使用右侧追加入口。

Main 标题栏、窗口控制和底部播放器骨架不是扩展的隐式 target；它们只能
由播放器入口或未来另行批准的应用组合提供。

## ModernX 默认播放器

Main 的时间/进度消费使用 player.src.context.PlayerSelector 和 PlayerProvider 的 Store 身份依赖，
与 Main shell 的其他 snapshot 字段依赖分开。DefaultAppState 持有默认 Main 描述，
时间变化只重建相关 Timeline/时间标签；theme、display、metadata 等仍走原依赖。
selector 自有订阅在 Store replacement 和 dispose 时释放；手动无 Store 的
PlayerProvider 保持完整 snapshot 回退，不绕过 Snapshot 的 readonly/复制保护。

PlayerProviderElement 区分完整 snapshot 与 store-only 依赖。store-only 目标只在 Store
更换时因 Provider 通知重建，selected 值仍由自有 Store 订阅更新；builder 进行完整
Provider 查询时升级为完整依赖。时间标签将此订阅复用到既有 State，保留本地 toggle。

默认播放器采用 ModernX 的产品行为，但不复制其 mpv/ASS 单体实现。默认能力包括：

- 顶部媒体标题、窗口最小化/全屏/关闭按钮；
- 底部媒体 metadata、播放/暂停、相对 `seek(-/+10)`；
- 固定布局 `Timeline`：媒体 Slider，包含当前进度、buffer range、handle、时间显示和拖拽；
- 拖拽结束通过 `HostActions:seek_to(seconds)` 发送绝对 seek，输入 capture 在移出控件后
  仍归原目标；
- `PlayerSnapshot` 的播放/EOF、缓存、playlist/chapter/track、metadata、window 和 audio
  字段由 host 映射；外部能力通过 `capabilities[name].status` 表达
  `available`/`unavailable`/`loading`/`error`；
- 统一正数 scale、`PlayerThemeData` 颜色/字号、hover color 和 paint-only hover scale；
- timeout AutoHide 与 frame-clock fade/top/bottom hover zone；默认 fade 为 150ms、top zone
  为 40px、bottom zone 为 175px；
  hidden Main 只在启用 zone 内唤醒，visible Main 在 zone 外 activity 立即隐藏；resize 后
  同一 root/canvas/presenter 更新输入区域。`Main.window_top_bar` 的 `auto` 模式按
  `PlayerSnapshot.fullscreen`、`border`、`title_bar` 决定顶部栏和 top wake zone；`yes`/`no`
  可由播放器组合显式覆盖。
- `PlayerThemeData` 映射 ModernX 的 `original`/`reduced` layout option、180px controller、
  seekbar/title/time/chapter/window-control 尺寸、颜色、blur/border intent 和宽度阈值；
  `PlayerLayout` 通过 `Positioned` 共享同一 root-space offset，使绘制、命中和 pointer
  regions 保持一致。
- 生产 `player/src/composition.lua` 使用 ModernX 默认 `1.5` uniform scale；`LayoutScaleBox` 负责将
  display-space 输入逆映射到 PlayerLayout 的逻辑坐标。

进度、buffer、handle、hover scale 和颜色是 paint-only；时间线高度、统一布局 scale 和
结构变化分别走 layout 或 rebuild。`LayoutScaleBox` alignment setter 在 paint
invalidation 外同时 invalidates input snapshot。

当前已实现 seekbar/volume tooltip、ModernX hover/pressed/glow、seekable cache ranges、
persistent progress ranges、thumbfast capability fallback、description panel AutoHide 保持、
download/SponsorBlock capability consumers 和 metadata/idle states。YouTube comments 仍保持
explicit `unavailable`，不作为默认集成。

完整 ModernX 配置/全局快捷键兼容、季节性 idle 装饰、自动修改 `sub-pos` 的字幕避让、多
host overlay、focus/IME 和非批准第三方脚本 UI 仍未实现。240 Hz 下的播放更新失效成本
需要真实播放场景评估，方法见 [tools/README.md](../../tools/README.md#hover-probes)。静态 ASS 不使用 `\move` 或 `\t`。

旧 `player/src/composition.lua` 三行三列 scaffold、九个固定 id 和 `more` 已从当前生产入口删除。
Navigator/Route 显式管理页面；host-level 多 overlay 尚未提供。

应用组合按 Main 的实际 uniform scale 将唤醒区换算到 display space，AutoHide 消费
换算后的区域。顶部控件位于 0～30px 逻辑行，上下渐变源位于 viewport 外并覆盖水平边界。
按钮 hover glow 使用 `RenderText` 的 paint-only override 在原位置绘制额外模糊字形。
文字度量与 ASS shadow 保持原值。不可用按钮以 alpha 215 保留视觉树，可以同步前景样式，
且不注册 pointer handlers。音量 0 对应 `volume_mute`，静音对应 `volume_off`。
Tooltip 使用控件上沿的 bottom-center anchor，文本变化先局部准备，位置变化只更新绘制，保持布局、
输入快照和 seek capture target 不变。播放器组件按几何、控件、文本、描述和数据
划分职责；`PlayerLayout` 的 aggregate/direct-module identity 保持一致。

`AutoHide` 在控制器开始隐藏时通知保留的子 State；player 可见性适配综合全部祖先
AutoHide policy，向通用 Tooltip 提供可见性/取消边界，立即清理 hover 和外部 thumbfast，
不等待 fade 完成或鼠标 leave。淡出期间仍保留原控件输入/capture，但不产生新
tooltip/thumbnail 请求；下一次重显后的真实 move 恢复预览。controller replacement、
nested AutoHide、capability loss 和 dispose 均清理；可见性变化通知不在每次移动遍历树。

固定文字 tooltip 在重显后的真实 move 上恢复，不要求先离开原按钮 hitbox。
时间线预览通过当前命中路径的 hover move observer 更新，
拖拽 capture 期间时间与 thumbfast 继续共享当前位置；移出时间线仍清理预览。
`Timeline.on_seek` 在 start 时固定本次生命周期回调，Widget 重建替换的非 nil 回调用于
下次操作；end/cancel 释放旧回调，禁用或移除 seek 回调仍取消当前操作。
默认 `mouse_seek_pause` 只在拖动改变位置后暂停播放中的媒体；普通点击仅 seek。
本次拖动持有的 pause 在 release/cancel、能力失效或卸载时恢复，原本暂停的媒体保持暂停。

thumbnail 的请求、时间标签和边框共享取整后的 host 像素坐标。`PlayerThemeData` 提供
`thumbnail_border`（默认 1）、`thumbnail_border_radius`（默认 5）、
`thumbnail_border_color`（白）和 `thumbnail_border_outline`（黑）。尺寸以实际像素计，
外描边为 1px，圆角限于 border padding；border 为 0 时不绘制边框。边框用同一 Canvas
绘制到外部矩形预览后方，没有额外 presenter；thumbfast 图像本身仍由外部脚本负责。

## Define 是扩展唯一入口

扩展在初始化时向 DefaultApp 提供 Widget。挂载后的 State、页面、消息和配置响应由扩展
管理，可使用宿主提供的受控 API。[Define 协议](HOST.md#define-与扩展内容) ·
[播放器 Slot](#播放器-slot)

## 应用区域所有权

当前应用公开的最小组合边界为：

| 区域 | 所有者 | 扩展能力 |
| --- | --- | --- |
| `main` | DefaultApp/Main | 播放器固定 UI；扩展只能通过明确 Slot 影响允许内容 |
| `extension` | DefaultApp | 一个初始化期 Widget 内容边界，内部布局由扩展负责 |
| `window_layer` | WindowLayer/Navigator | 空根或受控 Page/Popup 内容，不创建第二个 runtime |

默认应用在启动时挂载，封存后的贡献先经 Slot 组装再进入根更新。WindowLayer 的运行时
页面变化由 NavigatorState 的 `push`、`pop` 和 `set_pages` 驱动。

## 配置和对外接口热更新

配置和对外接口的热更新指数据与事件更新，不包含 Lua 源码或扩展模块代码重载。
当前状态传播链路见下文；统一配置解析和完整配置 schema 尚未提供。

数据更新使用以下流程：

```text
user config / public API data
    → parse and validate
    → immutable Config/API snapshot
    → Provider/State or explicit RenderObject setter
    → existing dirty propagation
    → scheduled frame
```

规则如下：

- 运行时配置更新必须经过校验和状态传播管线；
- 播放器对外公开的数据/API 更新接口由播放器维护稳定版本和生命周期；
- 扩展需要响应更新时，可以订阅预先提供的接口，也可以在自己的 Define 内容中
  设计消息/状态协议；
- 更新接口不是第二个扩展注册入口，不能绕过 Define 注入新的 Widget 内容；
- 更新不重新执行扩展源代码，不清空 `package.loaded`，不改变 Widget class identity；
- 结构变化通过扩展自己的 State/build 或 DefaultApp 公开的受控更新接口完成，不能直接
  修改已挂载 Widget；
- 配置/API 订阅必须在扩展或 State 销毁时清理，不能重复注册。

Lua 代码热重载不属于当前播放器 API。它涉及 class identity、State 保留、controller、
宿主回调和 mpv script-message 清理，应作为独立的开发工具设计。

### 当前状态传播

播放器时间/描述/文件大小预览保留原Positioned区域及锚点，区域内Align将loose约束
传给内容GestureDetector。自然内容与明确时间占位决定hitbox，长串按可用宽度裁剪。
hover foreground/glow仍paint-only，不以glyph image高度改变控件行高。

PlayerTimeWidth按字体/shape/服务环境及格式、符号、suffix准备十种同数字整串候选，
每个实际原标签仍整行校验。已观察宽度在同template中不收缩；这不是任意比例字体
宽度上界保证。template最多32项/每项4096bytes，环境改变重置。PlayerTimeDisplay和
PlayerTimeTooltip分别在State中持有策略，重建不重复初始化占位，显示文字保持原文。

当前已提供以下最小更新链路：

```text
mpv property / host API event
    → validate / create PlayerSnapshot
    → PlayerStore:replace
    → PlayerScope subscription
    → State.set_state
    → BuildOwner / Scheduler frame
    → PlayerProvider dependents rebuild
```

核心入口位于 `player/src/context.lua`，不依赖 mpv；宿主桥位于
`host/mpv_player_context.lua`。`host.mpv_player_app.PlayerHostApp` 接受可选
`player_store` 并把 root 放入 `PlayerScope`；通用 `App` 不承担媒体订阅。
`MpDefine` 可以把同一个 Store 暴露为受控的 `player` module。

Store 以替换 Snapshot 表达状态变化，保留调用方数据。订阅按注册顺序通知，返回可幂等
`dispose()` 的句柄。PlayerScope 挂载时订阅 Store，通过 PlayerProvider 向依赖者传播
替换后的快照，并在 State dispose 时释放订阅。宿主观察器和扩展订阅由各自的所有者清理。

活的只读视图保留 backing snapshot/table。正向缓存弱化 key 和 value，反向映射只弱化 key。
LuaJIT 的弱 key 表不具备 ephemeron 语义，带强回指的 value 会阻止旧快照回收。丢弃的
视图可回收，仍存活的原始快照可重新生成视图。

需要局部更新的消费者可以通过 `PlayerStore:subscribe_selector()` 选择播放、窗口、列表或
metadata 子集；只有 selection 结构变化才回调。`MpPlayerContext` 的默认 property bridge
在播放器 host 适配中使用 coalesced batch observer，相关属性在一个 Store replacement 中提交，避免
chapter/track/window 中间快照。thumbfast、yt-dlp 等外部能力由 host adapter 发布明确的
loading/available/error 状态。缺失能力为 `{ status = 'unavailable' }`。`PlayerCapability`
让 builder 直接消费这些快照状态。

`PlayerProvider.of(context)` 返回最近的同类 Provider Widget，缺少祖先时抛错。
`maybe_of()` 在该情况下返回 nil。[Provider 生命周期](WIDGETS.md#buildcontextprovider-与播放器状态)

## Page/Route/Navigator

WindowLayer 可以挂载由应用或扩展持有的 Navigator。生产宿主仅在当前可处理返回时接管
ESC。页面、结果和 barrier 的完整生命周期由框架定义。
[逻辑导航](WIDGETS.md#逻辑导航) · [输入接线](INPUT.md#输入-section-分区)

### 开发 Demo

`main.lua` 的 `demo_enabled` 开关控制开发内容注入，默认开启。
入口发布受保护的 `development-demo` 模块，再执行单次 Define payload：
`app.window_layer` 贡献 `DemoLauncher`，`player.controls.right` 追加按钮。
两个 Widget 共享一个 runtime controller，内容和按钮都由 Define 构造；
`player.src.composition.build_app()` / `build_app_description()` 不接受 extension/pages 形参。
开发 scope 保留一个 starter，直到初始化窗口关闭再 seal，允许其他脚本先登记贡献。

点击置顶按钮左侧的 Demo 图标打开演示；**Close Demo** 移除页面、释放 Demo State 和消息，
再打开会创建新的 Demo。关闭时 WindowLayer 没有页面；打开时拦截背景点击，防止点击下方
播放器。按钮继承 Main 的字号、颜色、glow、scale、AutoHide 和右侧按钮间距。
`demo.lua` 的 Page builder 在 mounted context 中取得 Navigator handle；按钮事件复用
该 handle，返回结果通过 `RouteResult` 更新首页 State。首页不占用 ESC，页面打开期间
重复打开命令被忽略；Demo dispose 释放消息注册及待完成的 result 订阅。
操作命令和可观察结果见 [test/README.md](../../test/README.md#demo-navigation)。

## 逻辑 Overlay 与未来 host layers

DefaultApp 的三个 Entry 共用一个 Theatre，其可见性、遮挡和保留状态沿框架生命周期更新。
生产拼装只创建一套内容 presenter。宿主 `overlay.z` 与多层呈现的扩展方向在各自入口维护。
[逻辑 Overlay](WIDGETS.md#overlayentry-与-theatre) · [宿主呈现](HOST.md#多层-overlay) ·
[路线图](ROADMAP.md#逻辑页面与-host-layers)

## 回归要求

- 扩展只能通过 Define/Slot 进入 DefaultApp 的初始化扩展边界；
- Main、Extension 和 WindowLayer 边界清晰，初始化冲突可诊断；
- 运行时数据更新经过 snapshot/Provider/State 或明确 setter；
- 扩展代码不因配置/API 更新而重新加载或重复注册；
- 同一逻辑 Overlay 的 entries 支持更新、隐藏、移除和真实 State dispose；
- hidden/occluded entry 没有绘制输出和交互区域，maintain_state 内容仍可保留；
- 应用组合、逻辑 Overlay 和导航分别进行离线、stub 及相关 real-host 验证；
  host-level layer 必须单独建立验收范围。
