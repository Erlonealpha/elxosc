# 基础控件与 Material

本页记录框架控件、Material 默认样式和组件组合的细节。[Widget 方向](../WIDGETS.md#控件层)

## 组件归属

公共 collector 使用 widgets/material，基础源采用 src.widgets.*，
样式源采用 src.material.*。删除旧 widget、widget.widgets 和 basic/layout 二次整合入口，
所有调用者迁到 owning source 或新 collector。整合表仍仅导出成员，不附加子模块。
RenderSlider/RenderLinearProgressIndicator 的视觉字段由上层显式提供；Material wrapper
保留当前默认值。Icon 的 bundled font 默认作为资源兼容约定保留，字体/variation
约定独立于 glyph/layout 实现，Material 提供命名字体集合入口；自定义字体不携带该约定。

当前 runtime 与基础组件在 `lib/src/widgets/` 扁平
组织，Widget 基类对应 framework.lua；Element/State/Binding/Builder 等各保留功能文件。
布局、文字、CustomPaint、gesture、Provider、Visibility、Overlay/Navigator、通用
Tooltip/HoverText/Icon 属基础 widgets。设计 Theme 和整个按钮 family、现有有样式
Slider/LinearProgressIndicator 属 `lib/src/material/`，Material 重导出 widgets。
widgets 不反向 require Material/player/Define。

WidgetsApp 已只提供 display/default_text_style/child/key；默认文字保持 14px TextStyle。
Theme/PlayerTheme/HostActionsScope/PlayerScope 由 Material/player 的上层 assembly 明确包装。
PlayerContext、HostActions、Timeline 与 AutoHide 归 player；bind/DSL/Slot/SlotBuilder 归
define。ContextBuilder/call_context 与通用 callback/result 校验仍归框架，define.builder
复用该校验而保持 SlotBuilder 的挂载前参数边界。

RenderSlider/RenderLinearProgressIndicator 的数值、输入、layout/dirty 与配置校验留 render；
设计颜色/尺寸默认移到 Material wrapper，render 接收明确 config，不引用 Material Options。
Timeline 已迁到 player，继续继承同一 RenderSlider。HoverText 改用基础 gesture/text visual
机制解除 ButtonBase 依赖，保持 hover/点击效果。Icon 当前字体/variation API 与默认视觉
保持，生成的字体声明为框架资源；当前没有 RawIcon 或完整图标主题 API。

Tooltip 不再识别 AutoHide 类/私有 State hook。它提供通用取消/可见性清理边界，player
适配在 fade 开始立即释放 thumbfast，并维持淡出期间的现有 pointer capture。Opacity/
Offstage/Visibility 的 paint/input 生命周期不随 AutoHide 迁出而改变。

模块名和类型规则见 [架构](../ARCHITECTURE.md)。

## 控件层

`lib/src/widgets/` 与 `lib/src/material/` 按职责拆成：

- 布局：Padding、Align、SizedBox、Container、Flex/Row/Column、Stack、
  ConstrainedBox、LimitedBox、OverflowBox、UnconstrainedBox、FittedBox、
  OffsetBox、TransformBox、LayoutScaleBox；
- 内容：Text、Icon、CustomPaint；
- 通用输入：GestureDetector、HoverText、Tooltip；
- Material 样式：Theme、Button 及其样式/变体、IconButton、Slider、LinearProgressIndicator。

widgets 和 material collectors 只重导出独立模块成员；旧 basic/layout 聚合已删除。
新增控件应优先创建所属层独立模块，再补 collector、模块 README 和加载/行为
测试。

`RepaintBoundary({child, key})` 和 `RelayoutBoundary({child, key})` 是单 child 的不可变
描述，沿用现有 Element 生命周期。局部调度、dirty 和保留命令由 render 层处理。
[布局隔离与绘制重放](RENDER_PIPELINE.md#布局隔离与绘制重放)

`Tooltip` 在原树中绘制 hover 标签，默认按实际 child 尺寸居中；显式 anchor/bounds
使用同一逻辑坐标空间。标签测量只在文本/样式改变时进行，pointer 移动只标记 paint，
保留输入 snapshot 和 child click/capture。AutoHide 隐藏和 State.dispose 调用 hover
清理 hook；外部预览由调用方通过 hook 接入，标准组件不读取宿主 capability。
`PlayerTooltip` 只提供播放器默认样式。

`Slider` 独立负责有限 `min <= max` 区间内的受控数值选择、可选 `divisions` 和
`secondary_track_value`。`on_changed(value)`、`on_change_start(previous_value)` 和
`on_change_end(final_value)` 分离；取消也通过 end 完成交互。缺少 changed 回调或
空区间禁用输入。Widget 发布新 value 才改变显示值，RenderSlider 始终复用，值更新
只标记 paint。默认水平轨道有留白、thumb/overlay 和明确 disabled 样式；无界布局使用
144 逻辑像素轨道加留白。当前支持 tap-and-slide；wheel 由外层 GestureDetector 决定。

`LinearProgressIndicator` 只读显示 0..1 进度，finite value 在边界 clamp；nil 表示
不确定进度，通过 State-owned ticker 在 Scheduler/frame clock 上更新 paint。确定进度
和 dispose 停止 ticker，不确定模式要求 Scheduler。它没有 thumb、seek 或 pointer API。
播放器 `Timeline`/`RenderTimeline` 在 Slider 基础上扩展章节/cache/range 绘制与媒体
seek phases，核心拖动/capture 复用 RenderSlider。原混合 ProgressBar/SeekBar 入口移除。
volume 的对数映射与 timeline seek 仍属于播放器业务层。
`HoverText` 复用 RenderText 的 foreground/glow paint-only 更新，播放器时间格式
切换保留在 `PlayerTimeDisplay` State。

参考本机 Flutter `9b575904345`：
[`slider.dart`](https://github.com/flutter/flutter/blob/9b575904345/packages/flutter/lib/src/material/slider.dart)
的受控数值、独立回调、空区间禁用和 track/thumb；
[`progress_indicator.dart`](https://github.com/flutter/flutter/blob/9b575904345/packages/flutter/lib/src/material/progress_indicator.dart)
的 determinate/indeterminate 划分和 ticker 生命周期。
这里实现该行为分离与当前框架绘制/输入契约，不宣称完整 Material、focus、semantics、
RangeSlider 或 SliderTheme shape API；ASS 动画仍为每帧静态输出。

[文本消费者与局部准备](TEXT_LAYOUT.md#widget-消费者与局部准备)
