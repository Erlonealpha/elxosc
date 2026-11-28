# 文本排版、测量与定位

本页记录 TextLayout、Paragraph、ASS 文本后端及 Widget 消费者的行为。[渲染方向](../RENDERING.md#canvas-和文本) · [文本源码入口](../../../lib/src/text/README.md)

## Canvas 和文本

`TextStyle` 只表达样式意图（包括受控 blur/outline/shadow），`TextPaint` 负责九宫格 anchor 和视觉偏移；
`Paragraph.size` 是自然文本尺寸，`RenderText.size` 是受约束的布局盒。

普通文本定位规则：

| `TextStyle.align` | RenderText 目标 | ASS |
| --- | --- | --- |
| `left` | 中左 | `\an4` |
| `center` | 中心 | `\an5` |
| `right` | 中右 | `\an6` |

如果传入显式 `TextPaint({ anchor = ... })`，它覆盖样式对齐并允许 `\an1` 到
`\an9` 的完整映射。`TextPaint.offset` 只进入绘制变换，不改变布局或 hit test。

## 有限多行文本

TextStyle.max_lines为nil或正整数，overflow为visible/clip/ellipsis（默认visible）。
TextLayout保留原文及每行UTF-8字节半开范围（1-based）、自然width、source/reason；
行范围不含硬换行。CR/LF/CRLF分行，tab展开4空格，连续/前后空白保留。
空source没有行，尾部硬换行保留空行；max_lines最多准备额外一行判断截断，完整source仍校验UTF-8。
Latin词边界优先、CJK有限断行、长词按支持的grapheme拆，单簇过宽保留overflow。
支持常见组合标记、variation selector、emoji modifier/ZWJ/RI及Hangul组合，非完整UAX规则。
NBSP不作为普通词边界，超长单元仍可逐簇拆；不承诺Indic/full bidi编辑等未覆盖组合。
max_lines限制结果行；ellipsis测全部支持的prefix+省略号整串，取最长实测可容纳prefix，
不能假定负字距/shaping宽度单调；窄于省略号显示空行。省略号不消耗原文字节。
TextStyle.copy_with的nil沿用现有字段，清除max_lines需fresh style。Paragraph复制行数组及metrics，
with_style只用于保留排版的paint样式替换；手动构造的旧Paragraph可省略metrics。
ASS多行按逻辑line_height输出逐行静态events，空行也保留推进；单行九anchor行为保持。
Paragraph顶部由paragraph高度及纵向anchor确定，各行middle anchor在(index-0.5)*line_height；
同一横向anchor对齐每行而非强制短行占满自然宽度。视觉offset与正scale照常作用。
clip/ellipsis只在受约束RenderText盒溢出时裁剪。paint消费最终行，不能重新测量/断行。

## 文本测量服务

`TextLayoutScope`提供树作用域的TextLayout及环境generation；Text的显式text_layout
优先于最近scope，模块default只用于无宿主资源的离线回退。环境替换沿Inherited依赖
重新布局，RenderObject继续复用；Tooltip同时失效旧paragraph。

ASS布局器通过注入measure_ass函数取得整行左右anchor的同侧坐标差分，返回与ASS
定位一致的自然跨度，不把image bbox宽高当成font advance/baseline。两差分的差不得
超过2逻辑px，测量模板无clip/effect且bounds位于实际OSD内部；越界、未知空白或不可靠
结果退估算。空串/字号0无需native，纯space/NBSP使用具体数量的marker差分。
测绘共用shape与escape编码，保留边界space，显式禁用ASS自动软换行；逻辑行高仍独立。

`AssTextLayout:measure_line`返回width/source/reason，source为native/estimate/empty；
line_width保留number接口。LRU按等价shape值缓存，默认512项、256KiB原文与key字节，
不含color/glow/align/line_height/约束。故障停止该环境的native请求，环境替换可恢复。
不同App拥有独立服务与cache；cache_stats提供统计副本，不改变布局结果。

## Widget 消费者与局部准备

`TextLayoutScope({layout, generation, child})`位于基础ambient模块，提供最近树作用域的
文本服务。Text显式text_layout优先；否则监听scope的layout identity及generation，
最后回落无宿主资源的module default。更新scope沿正常Inherited/build流程重新布局，
不替换可复用的RenderText。Tooltip在dependency更新时丢弃旧paragraph并请求paint；
Tooltip的局部准备通过RenderOwner队列在layout后、paint前完成，读取同帧最终label；
固定label移动只paint，shape/服务generation变化重新准备。dispose取消待执行callback。
TextStyle的max_lines/overflow由Text布局决定可见行与原文关系，ASS按逻辑行高绘制最终行；
clip/ellipsis裁剪溢出的受约束盒，不扩大命中。Tooltip准备使用bounds_width减双侧margin，
显式wrap/ellipsis样式可复用有限多行；bounds变化失效准备，默认样式wrap=false。
HoverText外层Align负责原区域定位，GestureDetector围自然内容及明确min_width，
Text的clip选项仅在自然宽度溢出时裁剪有限布局盒，短文本不新增clip或改变glow。

[宿主测量实例](ASS_BACKEND.md#app-的文字测量实例) · [文本验证](VALIDATION.md#文本测量与性能证据边界)
