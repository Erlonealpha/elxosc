# 默认播放器布局与控制交互

本页记录 Main 的布局、样式、可见性、预览和媒体 seek 行为。[播放器方向](../PLAYER.md#modernx-默认播放器)

## 默认应用与布局

`DefaultApp` 是可替换的播放器应用根。WindowLayer 无内容时返回 `SizedBox.shrink()`，
应用可以在该层显式提供逻辑页面 owner，继续使用同一个根与 presenter。Main 在外层使用
统一正数 scale，内部以 `PlayerThemeData` 定义的 root-relative `Stack`/`Positioned`
几何定位标题栏、窗口控制、底部 metadata、时间线和播放控制。
[应用构成](../PLAYER.md#应用构成)

### 外壳与填充

播放器内部先声明顶栏、媒体行、中央对称组和两侧组，再把已组装的内容填入位置。
`original` 把经过时间、弹性章节和剩余时间放在同一行；`reduced` 把时间放到轨道两端，章节独立。
预设选择只负责取出冻结的声明，既不执行动作，也不访问挂载中的上下文。内容可以使用当前位置的
约束、实际文字度量和动作；不以预设名选择布局。背景、轨道及其预览共用区域，描述浮层最后合成。

播放键保持在视口中央，两侧各自消费剩余空间。格宽、间距来自角色；可选项放不下时释放位置，
成对导航按钮共同进退，扩展组整体收起。禁用控件可以保留视觉占位。极小窗口不创建零宽轨道输入。
回归用独立几何基线、内容替换及第三份测试声明验证，并覆盖预设切换、空组、热更新及实际指针命中。

播放器内部用 `shell.base()` 取得共用控制组与默认显示阈值。媒体行从控制行往上排，第二个参数是与下方带的间距，第三个参数为真时把时间和可选章节合成一行。以下示例把章节移到标题旁：

```lua
local shell = require 'player.src.shell'
local preset = shell.base()
    :row({ 'time_left', 'time_right' }, 28, true)
    :row({ 'seekbar' }, 5)
    :row({ 'chapter', 'title' }, 16)
    :freeze()
local layout = require('player.src.geometry').resolve(preset(), 1280, 720, { has_chapter = true })
```

`:group` 替换一组的顺序，`:spacing` 设置水平内距、底部控制行中心距及可选的媒体文字列间距。
同排标题、描述和独立章节之间默认留 12 逻辑像素；空间不足时缩小间距，单列不留空隙。
`:thresholds` 替换两侧的宽度门槛。
内置预设沿用渐进显示策略：跳转和章节导航每少一对，门槛下调 100 逻辑像素；实际空间始终是硬限制。
另设门槛时默认按声明的宽度生效，只有显式传入第二个参数才会按缺席的导航组下调。
`:freeze()` 校验并复制声明；工厂每次返回独立副本，内置预设各取一次供解析器复用。
`visuals.fill` 按位置名填入组件，浮层复用同一边界。扩展仍经 Define 登记；位置名不增加 Slot。

## ModernX 默认播放器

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

Timeline 和常驻进度由现有渲染节点建立绘制边界，扩展 hitbox 和 capture 保留。默认 Tooltip 浮层在所属 Entry 后合成，条内 hover 只更新浮层内容。[浮层合同](NAVIGATION.md#tooltip-浮层)

当前已实现 seekbar/volume tooltip、ModernX hover/pressed/glow、seekable cache ranges、
persistent progress ranges、thumbfast capability fallback、description panel AutoHide 保持、
download/SponsorBlock capability consumers 和 metadata/idle states。YouTube comments 仍保持
explicit `unavailable`，不作为默认集成。

完整 ModernX 配置/全局快捷键兼容、季节性 idle 装饰、自动修改 `sub-pos` 的字幕避让、多
host overlay、focus/IME 和非批准第三方脚本 UI 仍未实现。240 Hz 下的播放更新失效成本
需要真实播放场景评估，方法见 [tools/README.md](../../../tools/README.md#hover-probes)。静态 ASS 不使用 `\move` 或 `\t`。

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
默认播放器按下立即提交 seek。在有帧时钟的 App 中，中间 seek 至少间隔 100 ms，窗口内只
保留最新目标，并在到期后的首个可用帧补发。释放先提交最终目标，再提交本次持有的暂停恢复。
默认 Timeline 拖动优先使用宿主提供的异步绝对 seek 和暂停切换，两者进入同一命令队列。
mpv 启动参数 `--script-opts=elxosc-timeline-async-seek=no` 将该路径切回同步。
取消、控件卸载和媒体更换会丢弃待发目标。mpv 的文件事件覆盖同一路径重载。
Timeline 捕获时按光标的横坐标绘制进度和手柄，移出命中区仍继续跟随，超出两端时取端点。
Main 内的捕获阻止唤醒区外的移动和不活动超时触发淡出。
释放时提交释放位置，结束后由快照接管显示。
公开 `Timeline.on_seek` 每次有效拖动仍报告位置，调用方决定如何处理。

thumbnail 的请求、时间标签和边框共享取整后的 host 像素坐标。`PlayerThemeData` 提供
`thumbnail_border`（默认 1）、`thumbnail_border_radius`（默认 5）、
`thumbnail_border_color`（白）和 `thumbnail_border_outline`（黑）。尺寸以实际像素计，
外描边为 1px，圆角限于 border padding；border 为 0 时不绘制边框。边框用同一 Canvas
绘制到外部矩形预览后方，没有额外 presenter；thumbfast 图像本身仍由外部脚本负责。

## AutoHide 的挂载与淡入淡出

`AutoHide` 只包裹 MainEntry。淡出完成前仍绘制 Main，保留命中、pointer regions 和当前
capture。完成时通过 `RenderOpacity.hidden` 停止绘制和命中，`maintain_state=false` 时
在后续 build pass 卸载 Main。淡入先恢复 `hidden=false`，再逐帧更新 alpha。Extension 和
WindowLayer 的 State 由各自的 entry 持有。

## 扩展按钮

左右按钮可以来自多个 scope。使用默认位置和优先级时按登记顺序追加，显式顺序遵循
[插槽与贡献顺序](DEFINE.md#插槽与贡献顺序)。按钮格与间距取自 side 角色，默认 24×24、步长 45 逻辑像素。
左侧从音量控件后向内追加。右侧从外向内为全屏、循环、置顶、设置、扩展组、信息、截图、下载。
快捷弹出栏入口在扩展组靠设置的一端。空贡献不占空间；组与中央播放控件之间默认保留 21px，空间不足时隐藏该组。
按钮继承 Main scale、AutoHide 和默认控制器生命周期。贡献内容自己管理运行时行为。
原 `player.controls.extra_right_control` 单按钮入口已移除。

`PlayerControlBar` 拷贝 `children`，负责固定按钮格；`PlayerControlButton` 提供图标、点击
回调与 enabled 状态，复用 Main 的主题、hover/pressed/glow/disabled 样式。直接构造 Main
时可使用 `left_controls`/`right_controls` 传入 PlayerControlBar；默认入口先组装 SlotWrap。

Main 标题栏、窗口控制和底部播放器骨架不是扩展的隐式 target；它们只能
由播放器入口或未来另行批准的应用组合提供。

## 开发 Demo

`main.lua` 在启动时读取 `core.demo.enabled`。启用时，入口发布受保护的 `development-demo` 模块，
再执行单次 Define payload，向 `app.window_layer` 贡献 `DemoLauncher`，向
`player.controls.extension_popup` 追加按钮。两个 Widget 由 Define 构造，共享一个 runtime controller。
`player.src.composition.build_app()` 组装默认根。封存后，入口将 `build_app_description()`
提供的 Slot 描述与贡献组装，再更新 App 的根。
开发 scope 保留一个 starter 至初始化窗口关闭，其他脚本可以在 seal 前登记贡献。

悬停在设置旁的快捷入口，再点击弹出栏中的 Demo 图标。**Close Demo** 移除页面并释放 Demo State 和消息，
重新打开时创建新的 Demo。关闭时 WindowLayer 没有页面，打开时拦截传向下方播放器的背景点击。
按钮继承 Main 的字号、颜色、glow、scale、AutoHide 和右侧按钮间距。

`demo.lua` 的 Page builder 从已挂载的 context 取得 Navigator handle，按钮事件复用该
handle，返回结果经 `RouteResult` 更新首页 State。首页的 ESC 交回 mpv，页面打开期间忽略
重复打开命令。Demo dispose 释放消息注册及待完成的 result 订阅。
[操作与验证](../../../test/README.md#demo-navigation)

## 文本命中与时间占位

描述优先取快照的显式描述，再读媒体标签 `description` 或 Matroska 常见的 `DESCRIPTION`，最后才回退到艺术家、日期和文件大小等信息。

播放器时间/描述/文件大小预览保留原Positioned区域及锚点，区域内Align将loose约束
传给内容GestureDetector。自然内容与明确时间占位决定hitbox，长串按可用宽度裁剪。
hover foreground/glow仍paint-only，不以glyph image高度改变控件行高。

PlayerTimeWidth按字体/shape/服务环境及格式、符号、suffix准备十种同数字整串候选，
每个实际原标签仍整行校验。已观察宽度在同template中不收缩；这不是任意比例字体
宽度上界保证。template最多32项/每项4096bytes，环境改变重置。PlayerTimeDisplay和
PlayerTimeTooltip分别在State中持有策略，重建不重复初始化占位，显示文字保持原文。
