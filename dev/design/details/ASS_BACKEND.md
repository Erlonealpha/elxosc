# ASS 编码、呈现与宿主测量

本页记录 ASS Canvas 的编码边界以及宿主测量实例、调用方和原生 overlay 的生命周期。[宿主方向](../HOST.md) · [渲染方向](../RENDERING.md#ass-后端边界)

## 静态帧与变换

ASS Canvas 将矩阵变换降低为静态事件：路径坐标经过平移/缩放，文本使用
`\fscx`/`\fscy`，裁剪在最终逻辑坐标中求交。只接受有限正缩放；旋转、倾斜、
零/负缩放和任意仿射布局不能静默近似。

ASS `osd-overlay` 的 `ass-events` 不提供本框架需要的 PTS 动画推进，因此禁止
生成 `\move`、`\t` 等标签。`AnimationController` 每帧更新框架值，下一帧重新输出
静态 `\pos`、缩放或颜色参数。这样 UI 动画不依赖媒体播放状态。

## 单 Canvas presentation

DefaultApp 决定 Main、Extension 和 WindowLayer 的组合以及 Entry 内的父子关系。
`OverlayState` 通过同一棵 RenderObject 树的 Offstage/Stack 应用 Entry 的绘制与命中资格，
逻辑绘制顺序由该树决定。paint-dirty 的帧重置 AssCanvas 并按顺序展开逻辑层，仍生成完整的静态 ASS 数据。一个生产 App 持有
一个 AssPresenter，`overlay.z` 决定该物理 overlay 在 mpv 中的叠放顺序。

`ass-events` 的每个非空行是一条 Text event；mpv 的 `sub/osd_libass.c` 中
`update_external()` / `add_osd_ass_event()` 使用默认 Layer=0、递增 ReadOrder。后端保持
绘制调用顺序并拒绝一个 event 中的原始换行/NUL，不把 Dialogue header 或物理排序字段
暴露给 Widget。重叠颜色的真实宿主像素验证负责证明后写覆盖先写。

AssPresenter 将 OSD 尺寸向下取整为 `res_x`、`res_y`，让逻辑像素和 ASS 坐标一致。
它缓存最后一次成功提交的 ASS 与分辨率，只在数据或尺寸变化时提交。提交失败会抛错并保留
缓存，App 请求下一帧重新合成和提交。清空时提交空 ASS 并继续持有 overlay。空根完成布局和绘制后清除
dirty，避免持续产生空帧。App 退出时幂等移除 presenter，移除后停止提交。
[呈现实现](../../../host/mpv_primitives.lua) · [逻辑 Entry](NAVIGATION.md#overlayentry-与-theatre)

## ASS 图元编码

ASS rect/rrect直接编码与通用Path lowering采用相同subpixel、舍入、KAPPA、clip、
opacity和事件顺序；自定义_emit_path/subclass保留原路径。TextStyle仅缺color时构造
独立默认Color；RenderText没有实际override差异时保留原prepared paragraph。

## App 的文字测量实例

App拥有独立的隐藏AssMeasure session，按实际正OSD尺寸创建，不能借Presenter ID。
osd-font/尺寸变化及显式refresh_text_layout替换session、布局器和TextLayoutScope
generation，释放旧ID；无有效viewport保持离线估算。默认字体显式传入测绘编码。
native故障不在每帧重试，环境变化或显式刷新恢复；shutdown及部分初始化失败释放
自有测量资源。删除失败保留待清理session，显式刷新/再次shutdown可以重试。
删除持续失败时不继续创建ID，使用估算直到清理成功，资源保留量保持有界。

## 通用 ASS 测量

`host.ass_measure.AssMeasure({res_x, res_y})` 是通用宿主工具；App管理文本测量实例，工具
可显式创建独立实例。Widget仅消费注入的TextLayout。分辨率在初始化验证并向下取整一次，必须为有限正数且取整后至少为 1；
实例持有一个 mpv allocator-owned 隐藏 compute_bounds overlay，分辨率固定。它不使用
生产 presenter 的 overlay ID，也不把结果写回 TextLayout/RenderObject。

`measure(data)` 接受已编码的静态 ASS 字符串，直接返回原生 `{x0,y0,x1,y1}` 表；空表
表示空画面。失败返回 `nil, message, kind`，kind 为 `unavailable` 或 `error`。宿主命令
异常被保留；核心只检查输入/返回类型，不扫描可信 payload 或审计每个坐标。生成器和
外部输入边界负责 NUL/ASS 合法性，诊断适配负责数值/矩形审计及报告四态转换。

调用方负责在结束/异常路径 `dispose()`：成功清理返回 true，已清理/无资源返回 false；
清理失败返回 false,error 并保留 ID 供再次 dispose，实例始终关闭，不再接受测量。销毁
释放 payload 引用，移除命令带 data=''，只清理自有 ID。实例不注册 observer、timer 或
shutdown callback。核心没有结果缓存；实际 OSD、默认字体/样式仍影响固定 ASS 坐标的
测量，resize 后需要新结果。同步 Lua 调用没有可抢占的超时。

离线 CLI 复用每种 resolution 的实例，在整个批次结束后统一清理；报告层保留 schema v1、
严格外部输入校验、ok/empty/unavailable/error 和 bounds 转换。清理失败必须报告，不能
将其写成成功批次。CLI 通过 IPC deadline 和自有进程清理处理超时/宿主退出。

工具记录 payload SHA-256、场景版本、OS、mpv/Lua/libass 可得版本和实际 OSD 尺寸；
libass 版本从初始化日志提取，未暴露时明确为空。RecordCanvas 逻辑布局及绘制记录与宿主 bounds 并列，
不将二者强行等同；bounds 不能证明 glyph ink、baseline 或光学中心。字体回退必须在
报告中保留宿主 fontselect 日志。工具 schema、命令和限制见
[tools/README.md](../../../tools/README.md)。

[文本定位与测量策略](TEXT_LAYOUT.md#文本测量服务)
