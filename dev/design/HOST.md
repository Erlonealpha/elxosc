# mpv 宿主与 Define 协议

## 接线与资源所有权

语言包由宿主在启动时发现，扩展域在 Define 初始化期登记。[界面语言与资源域](details/LOCALIZATION.md)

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
处理命中和 capture，App 接线逻辑返回、单焦点文本输入（`elxosc-text-input` 按需启停，
`ESC` 按“聚焦输入框失焦 → 弹出层关闭 → 导航返回”分级消费）及 activity。
[输入边界](INPUT.md#输入区域模型) · [section 与分发](details/INPUT_ROUTING.md)

## Define 与扩展内容

Define 是扩展内容的唯一入口，登记限于初始化期。各 scope 提交首次成功的 payload，封存后宿主装配贡献，
更新同一 App 的根。`host/mpv_define.lua` 汇集各层 catalog 并提供 scoped facade。
脚本一次投递源码，共用 `core.define.window` 截止点。窗口内只编译登记；一次性业务消息等
[就绪通知](details/DEFINE.md#发送方就绪)后发送。默认界面可先呈现。
扩展在自己的候选内显式导出模块。定向接收使用就绪地址，向外广播使用独立的事件前缀。
初始化顺序由必需模块和接口主版本决定，贡献顺序仍以首次有效登记为准。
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
启动入口先注册内置 `core.*`/`player.*` Schema，随后在 Define 窗口开启前加载默认
`script-opts/elxosc.conf`（`file` 层）与仅限 `elxosc.`/`elxosc-` 前缀或已注册 `alias`
（如 `elxosc-timeline-async-seek`）的 `options/script-opts`（`script_opts` 层），按存储槽
隔离暂存未匹配原始键值。`ConfigStore` 支持零路径范围级多后端挂载（最长前缀匹配、
`key_mode = 'full' | 'relative' | 'name'`、`ignore_unknown`、`writable` 与单项 `storage`
覆盖）；`ConfBackend` 的 `section_mode = 'top_level'` 保证安全双向读写 `mpv.conf` /
`mpvnet.conf` 顶层键值而不破坏 `[profile]` 段落与未触碰行。
Define 窗口内扩展可通过 scoped `config` facade 调用 `register` / `use_storage`（支持
`preset = 'script_opts'`、任意 `path` 与自定义后端；失败随 payload 事务一并回滚，订阅纳入
`MpDefine` disposer）；封存点同步封存挂载表与 `ConfigRegistry`（之后禁止动态注册与新挂载），
解析各槽暂存项并对非忽略槽的残留未知键输出警告。持久化仅由显式 `save(options?)` 按需或按
范围分发写回，多后端部分失败时仅提交成功槽位并保留失败槽脏态。
扩展初始化期间延迟配置通知、禁止保存。每个候选在发布前执行[事务与路由预检](details/DEFINE.md#会话与事务)。

`host/mpv_player_app.lua` 监听 `player.timeline.async_seek` 热更新 `HostActions`，并在存在
`config_store` 时自动注册 `elxosc-settings` / `elxosc-settings-open` /
`elxosc-settings-close` / `elxosc-settings-toggle` 脚本消息、同步
`user-data/elxosc-settings-open` 状态并在退出时清理全部消息与订阅。

## 多层 overlay

一个 App 持有一个生产 AssPresenter，`z` 默认 2000。Theatre 管同一逻辑根内的 Entry，PipelineOwner 将逻辑绘制层按顺序合成为一份 ASS。
物理 overlay 的顺序由 mpv 呈现。多套生产 presenter 和跨 surface 输入属于未来能力。
[单 Canvas 呈现](details/ASS_BACKEND.md#单-canvas-presentation) ·
[多展示层方向](ROADMAP.md#逻辑页面与-host-layers)
