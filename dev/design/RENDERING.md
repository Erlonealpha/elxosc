# 渲染、布局与动画

## 约束布局

约束向下，尺寸向上，父节点定位子节点。RenderObject 的布局结果须有限且满足输入约束。
[约束代数与布局盒](details/RENDER_PIPELINE.md#约束布局)

## RenderObject 和 dirty

RenderObject 跨帧保存状态。setter 验证值并选择失效范围。纯视觉变化标记 paint，几何和
文字度量变化同时标记 layout 与 paint。结构变化经由 Widget 重建。
[失效与动画监听](details/RENDER_PIPELINE.md#renderobject-和-dirty)

## PipelineOwner 和 PaintingContext

PipelineOwner 管每棵树的布局、绘制和命中。PaintingContext 提供 child paint、裁剪和
Canvas 状态作用域。布局后处理局部 prepare，再更新输入区域和绘制。
[帧顺序与局部准备](details/RENDER_PIPELINE.md#pipelineowner-和-paintingcontext)

## Canvas 和文本

Canvas 用逻辑像素表达图元与变换。Paragraph 保存自然文本尺寸，RenderText 受父约束。
`TextPaint.anchor` 可覆盖 `TextStyle.align`。视觉 offset 只参与绘制。
[定位、断行与测量](details/TEXT_LAYOUT.md)

## ASS 后端边界

每个生产 App 使用一个 AssCanvas，按绘制顺序生成静态 ASS 事件。动画由框架帧时钟推进。
[事件编码与呈现](details/ASS_BACKEND.md) · [宿主 overlay](HOST.md#多层-overlay)

## 输入和绘制的变换

支持有限平移和有限正轴向缩放。OffsetBox 和 TransformBox 的变换用于绘制与输入逆映射。
LayoutScaleBox 的缩放参与布局。`RenderViewport` 与 `RenderListViewport` 将有限视口与内容
extent 分离，通过 `clip_rect` 与平移偏移协同绘制、命中和 `PointerRegion` 裁剪，滚动偏移变更
仅标 composition/paint 与 input dirty，不触发整树重排。裁剪、父节点边界和坐标逆变换共同决定命中。
[变换规则](details/RENDER_PIPELINE.md#输入和绘制的变换)

## 布局隔离与绘制重放

布局根据父节点是否使用子布局结果、节点尺寸是否仅由约束决定、有限双轴 tight 约束及根节点身份，自动确定隔离边界。生产帧的 RepaintBoundary 保留独立逻辑层，局部标脏时可以单独重录。宿主将各层按绘制顺序合成为一个 ASS 帧。直接 Canvas 绘制沿用既有重放与回退规则。
[条件、回退与预算](details/RENDER_PIPELINE.md#布局隔离与绘制重放)

## 当前限制

当前提供有限文本排版、有限视口滚动与一维虚拟化列表、单生产呈现和有界的局部渲染优化。完整文本度量与公开
Layer/Picture 仍属能力缺口。[文本与渲染方向](ROADMAP.md#文本布局与质量) ·
[边界的保留范围](details/RENDER_PIPELINE.md#保留范围)
