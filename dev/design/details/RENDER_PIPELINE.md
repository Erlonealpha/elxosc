# 约束、帧管线与渲染边界

本页记录 RenderObject 布局、失效、局部准备和重放的规则。[渲染方向](../RENDERING.md)

## 约束布局

布局遵循三个方向：**Constraints go down. Sizes go up. Parent sets position.**
`Constraints` 的四个边界必须归一，可用 `math.huge` 表示无界。RenderObject 必须在输入
约束内完成布局，非法或无穷的报告尺寸在布局边界拒绝。

- `unbounded()` 表示 `0..∞`。
- `expand()` 表示 Flutter 语义的紧无穷，只有与父约束合并后才会落地。
- `enforce()` 将四个边界夹入附加约束的范围，`tighten()` 将指定轴收紧到范围内最接近的目标值。
- 子节点的局部尺寸不因绘制偏移自动变大；父节点决定是否裁剪和是否扩大命中区域。
- `Stack` 的 `Positioned` parent data 由父节点根据有限 root constraints 计算 child size 和
  offset；同一 offset 同时进入 paint、hit test 和 RegionSnapshot，不把 ASS absolute
  coordinates 暴露给 Widget。

`FittedBox` 使用源/目标盒映射；`TransformBox` 保留子节点原布局尺寸；
`LayoutScaleBox` 把正轴向缩放纳入约束逆映射和最终报告尺寸。三者的区别是公共
语义，不能通过一个通用 scale 属性模糊掉。

## RenderObject 和 dirty

RenderObject 实例跨帧存活。setter 必须在属性边界验证值并选择最小失效范围：

| 属性 | 失效 |
| --- | --- |
| 平移、视觉偏移、颜色、纯绘制 scale、clip、subtree opacity | paint |
| 宽高、padding、约束、字号、行距、布局 scale | layout + paint |
| Widget 子树结构 | build，再按结果 layout/paint |

动画控制器不决定 dirty 类别；目标 RenderObject 的 setter 决定。动画监听在节点
脱离 owner 时必须解除，替换 controller/tween 时必须移除旧监听。

`OffsetBox` 的平移和 `TransformBox` 的平移、缩放只影响绘制与输入逆映射。
`LayoutScaleBox` 的缩放同时失效布局和绘制。其 alignment 若改变命中坐标，也要使
输入区域快照失效。[输入和绘制的变换](#输入和绘制的变换)

## PipelineOwner 和 PaintingContext

`PipelineOwner` 是 RenderObject pipeline 的规范名称；当前单根实现由
`lib/src/render/pipeline_owner.lua` 重导出既有 `RenderOwner` class，两个入口保持相同 identity。
它负责 viewport、layout/paint dirty、`flush_layout()`、`flush_paint()` 和 visual update
通知；每个 attached WidgetTree 拥有自己的 PipelineOwner。通用命中路径、hover/capture
仍归此 owner，mpv input section 和失焦/隐藏/resize 等取消策略及 presenter 归 host。
RenderObject 父节点将子节点的布局位置写入 `parent_data.offset`，绘制使用 Canvas 原语，
布局与命中只依赖逻辑几何。

RenderObject 以 `PaintingContext` 统一 child paint、offset、clip 和 save/restore。
生产帧用这个入口按绘制位置插入逻辑子层。直接 Canvas 入口仍可调用，层的组合独立于布局和命中。

内置变换节点也通过 `paint_child` 遍历；`with_save`/`clip_rect_and_paint` 在子绘制或
clip 抛错时仍 restore；`with_opacity` 使用同一 save/restore 边界应用 backend-neutral
子树 alpha，不改变布局、命中或 pointer regions。Record/ASS 等价、命中不变和异常后的
画布状态都有离线回归。

当前 frame 顺序为：transient/ticker → Widget build scopes → inactive finalize → layout
→ 局部prepare → input region snapshot → PaintingContext paint → presenter → post-frame callbacks。
RenderOwner.schedule_prepare按稳定callback合并、有序执行，cancel_prepare用于卸载清理。
layout 即使没有布局 dirty 也执行 flush_prepare。队列只请求帧，回调在输出变化时标记相应的绘制节点。
flush_prepare处理入队时的队列快照，准备中再次入队留到下一次flush，失败保留首错并执行其余项。
当前每个 production owner scope 仍只支持一个 root 和一个 Canvas；Binding
composition 不因 attached owner scope 增加而复制。

宿主 App 用共享 Binding composition 挂载自己的树，持有各树的 Scheduler、Canvas 与
presenter。`host/mpv_primitives.lua` 提供时钟和 presenter 适配器，资源由 App 清理。
`MpFrameClock` 将同一轮请求合并到一个 timer，App 采用 mpv 的 `estimated-display-fps`
或 `display-fps` 设置最小帧间隔。[宿主接线](../HOST.md#app-帧循环)

## 输入和绘制的变换

绘制变换必须有对应的输入逆映射：`OffsetBox`、`TransformBox`、`FittedBox` 和
缩放盒都要覆盖 `hit_test`/`pointer_path` 的局部坐标转换。内容画到布局盒外不自动
意味着它可点击；clip 和父节点命中边界仍然有效。

## 布局隔离与绘制重放

局部队列和保留命令预算由当前 PipelineOwner 管理。Canvas 提供私有能力检测，渲染边界
沿用通用绘制契约，保留命令的实现与具体后端隔离。

布局自动隔离符合任一条件的 RenderObject。

1. 父节点调用 `child:layout(constraints, false)`，其布局决策独立于该子节点的输出。
2. 节点设置 `sized_by_parent`，由 `__perform_resize` 根据约束报告尺寸，再由 `__perform_layout` 布置子节点。已挂载节点通过 `set_sized_by_parent()` 改变协议并使父布局失效。
3. 双轴约束 tight 且有限。
4. 节点是根。

省略第二个参数表示父节点使用子布局结果。对相同约束再次调用也更新父依赖。Align、Flex 和按右、下或 alignment 定位的 Stack 分支保留其尺寸依赖，固定 left/top 的定位项可独立布局。`RenderRelayoutBoundary` 与 `RelayoutBoundary({child, key})` 保留单 child 兼容入口，使用相同判定。owner 按紧邻可用边界截断传播，按浅到深处理去重队列。约束改变、detach/reparent 与换 owner 时重新核对边界。
局部布局仍失效 paint 和 input，布局干净时也会调用 `flush_prepare()`。
最后约束保存四个值；同对象字段变化也重新布局。layout/paint 失败保留 retry dirty，
执行中再次 dirty 留给后续处理，不被成功收尾覆盖。

`RenderRepaintBoundary`/`RepaintBoundary({child, key})` 在生产 owner 成为逻辑绘制层。最近已有层接收 paint dirty，局部重录时根和兄弟层可复用。父层记录按绘制顺序持有子层引用，clip、变换和逐图元 alpha 在同一 Canvas 组合时生效。层记录冻结 Canvas 绘制参数，可变绘制源变化时须标记 paint。卸载、隐藏、换根和换 owner 清理旧层引用。合成成功后发布新的层记录，失败保留后续处理。非录制操作使用直接绘制路径。

直接 Canvas 下，旧重放按原绘制位置加入命令。offset、transform、clip、opacity、font、subpixel 或 backend 环境变化时
完整绘制，避免重排浮点运算。内层 dirty 会失效外层片段，外层重建时干净的内层仍可重放。
未知 backend 或 operation、自定义 painter、未支持的子类和直接覆盖的方法均走完整绘制。
已知 built-in node 的绘制源值与已录制参数按值检查；保存快照不能代替源变化检测。
自定义 painter 闭包的外部状态不可推断，任何未来 opt-in 必须明确通知合同。
单边界64KiB/4096commands、owner1MiB/65536commands限制估计的私有数据量和命令数；
估计值不等于Lua/native allocator总量。超限/不支持不保留，detach/root replacement释放。
ASS 后端重新编码每次组合的逻辑命令。普通 Canvas 协议的 RenderCustomPaint 可以参与生产层录制，直接绘制继续提供后端专用 Canvas。采用位置以同环境工作量、逐事件输出和输入/布局回归验证。
[边界回归](../../../test/test_flutter_runtime/test_boundaries.lua) · [测量方法](../../../tools/README.md#hover-probes)

### 保留范围

当前布局使用有限结果和显式尺寸依赖协议，绘制层保留私有逻辑命令。已编码 ASS 缓存和 Flutter engine Layer 属于尚未提供的能力。

工具侧的静态子树 Record 重放不提供生产 boundary/cache API；真实输入坐标偏移
仍会使 region snapshot 失效。一般子树缓存需要独立定义样式、布局、文本、变换失效
和输入合同；输出等价与性能比较方法见 [tools/README.md](../../../tools/README.md)。
