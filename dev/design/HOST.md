# mpv 宿主与 Define 协议

## 接线与资源所有权

`host.mpv_app.App` 持有帧时钟、树、输入、显示和呈现资源。`host.mpv_player_app`
负责媒体观察、受控动作、主题和播放器 activity 路由。每个观察器、adapter 和 timer
只有一个所有者，负责正常退出和初始化失败时的清理。
[架构边界](ARCHITECTURE.md#依赖规则) · [宿主源码入口](../../host/README.md)

新增 script-message 或 property API 时，定义生命周期、错误处理和卸载行为，并覆盖
相应的 mpv stub 和真实宿主用例。

## App 帧循环

mpv 属性、输入和 dirty 通知合并请求帧，MpFrameClock 按显示刷新率限流。App 通过
WidgetsApp 注入 `DisplaySnapshot` 和默认文字样式，显示变化以新快照沿 Widget 依赖传播。
根 viewport 使用 mpv OSD 的紧尺寸，帧内依次完成构建、布局、prepare、输入区域更新和按需绘制。
[帧管线](details/RENDER_PIPELINE.md#pipelineowner-和-paintingcontext) ·
[ASS 坐标与提交](details/ASS_BACKEND.md#单-canvas-presentation)

## 输入

`MpInput` 将 RenderOwner 的区域与事件适配到 mpv section 和 mouse area。RenderOwner
处理命中和 capture，App 接线逻辑返回及 activity。
[输入边界](INPUT.md#输入区域模型) · [section 与分发](details/INPUT_ROUTING.md)

## Define 与扩展内容

Define 是扩展内容的唯一入口，登记限于初始化期。各 scope 提交首次成功的 payload，封存后宿主装配贡献，
更新同一 App 的根。`host/mpv_define.lua` 汇集各层 catalog 并提供 scoped facade。
[会话与事务](details/DEFINE.md#会话与事务) · [Slot 组装](details/DEFINE.md#插槽与贡献顺序) ·
[导入与发布](details/DEFINE.md#导入与发布) · [传输与默认环境](details/DEFINE.md#mpv-传输与默认环境)

## 通用 ASS 测量

App 为文本服务持有隐藏测量实例，字体或 viewport 变化时替换环境。
[测量与资源清理](details/ASS_BACKEND.md#通用-ass-测量)

## 配置/API 热更新

`MpPlayerContext` 观察 mpv 属性并发布快照，Define 的 `player` facade 提供
`get_snapshot()` 和 `on_update()`。宿主和 State 分别释放各自持有的观察器与订阅。
[状态传播](details/PLAYER_STATE.md#当前状态传播) ·
[宿主 facade](details/DEFINE.md#宿主包与订阅)

`host/mpv_config.lua` 与 `host/mpv_config_conf.lua` 协调三层配置系统的宿主生命周期：
Define 窗口开启前加载 `script-opts/elxosc.conf`（`file` 层）与仅限 `elxosc.`/`elxosc-`
前缀或已注册 `alias` 的 `options/script-opts`（`script_opts` 层），暂存未匹配原始键值；
Define 窗口内扩展通过 scoped `config` facade 注册 Schema（失败随 payload 事务回滚，
订阅纳入 `MpDefine` disposer）；封存点同步封存 `ConfigRegistry`（之后禁止动态注册），
解析暂存项并对残留未知键输出警告日志。持久化仅由显式 `save()` 写回 `.conf` 并保留注释、
空行与原有顺序。

## 多层 overlay

一个 App 持有一个生产 AssPresenter，`z` 默认 2000。Theatre 管同一逻辑根内的 Entry，PipelineOwner 将逻辑绘制层按顺序合成为一份 ASS。
物理 overlay 的顺序由 mpv 呈现。多套生产 presenter 和跨 surface 输入属于未来能力。
[单 Canvas 呈现](details/ASS_BACKEND.md#单-canvas-presentation) ·
[多展示层方向](ROADMAP.md#逻辑页面与-host-layers)
