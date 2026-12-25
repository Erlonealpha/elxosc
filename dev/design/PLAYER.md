# 播放器应用与扩展页面

`player/` 拥有媒体状态、动作、默认界面和可见性策略。宿主负责 mpv 属性、消息和动作接线。
[播放器源码入口](../../player/README.md)

## 应用构成

```text
ConfigScope（宿主提供 ConfigStore 时）
└── PlayerApp
    └── Theme → PlayerThemeConfigBridge → PlayerTheme → HostActionsScope
        └── WidgetsApp
            └── PlayerSettingsScope（启用设置面板时）
                └── Stack
                    ├── PlayerScope（宿主提供 Store 时）
                    │   └── DefaultApp → Theatre
                    │       ├── ExtensionEntry
                    │       ├── MainEntry → AutoHide → Main
                    │       └── WindowLayer
                    └── PlayerSettingsOverlay（按需挂载独立 Navigator + 设置面板）
```

Main 通过播放器外壳组合标题、窗口控制、媒体信息、时间线和播放按钮。完整与精简是同一外壳的行与分组预设，紧凑模式独立控制跳转语义。扩展提供 Extension 和 WindowLayer
的内容。AutoHide 只作用于 Main，其他 Entry 持有各自的 State。
[默认布局与可见性](details/PLAYER_CONTROLS.md)

### 播放器 Slot

| Slot | 操作 | 内容 |
| --- | --- | --- |
| `app.extension` | `set`（默认）、`replace` | Extension 区域的 Widget |
| `app.window_layer` | `set`（默认）、`replace` | WindowLayer 的 Widget，可包含逻辑页面 |
| `player.controls.left` | `append` | 左侧控制按钮 |
| `player.controls.right` | `append` | 右侧控制按钮 |
| `player.controls.extension_popup` | `append` | 底部右侧通用快捷扩展弹出栏条目 |

使用默认位置和优先级时，按钮按登记顺序追加。默认应用启动时挂载，封存后的贡献先组装再更新根。
三个追加位置的主版本均为 1，可作为延迟目标。扩展位置随父内容入选，父内容被替换时可回退
到快捷弹出栏。应用组装失败保留默认根。[位置规则](details/DEFINE.md#公开位置与局部失败)
右侧控制区由右至左排列为 `fullscreen → loop → ontop → settings → right_controls → info → screenshot → download`；
当 `player.controls.extension_popup` 非空时，`PlayerExtensionPopup` 触发按钮挂载于 `right_controls` 最右侧
（紧邻 `settings`），默认采用纵向弹出框形态（可控 `min_width`/`max_width`/`max_height`/`cross_alignment`、按子行自然宽度收缩对齐、与 `PlayerTheme` 联动的通用 `PlayerExtensionPopupRow` 行单元）、短延时 Hover 弹出与轻量动画（通过 `player.controls.extension_popup_*` 配置可调），
弹出期间通过 `AutoHideController:acquire_keep_visible` 保持控制栏可见。调试配置 `core.debug.paint_bounds` 可在运行期热切换渲染树布局边界与叶子中心线绘制。
扩展拥有其 State、消息和交互。[插槽与贡献顺序](details/DEFINE.md#插槽与贡献顺序) ·
[扩展按钮布局](details/PLAYER_CONTROLS.md#扩展按钮)

## ModernX 默认播放器

默认 Main 采用 ModernX 的布局、可见性和交互约定。Timeline 复用 Slider 的拖动与 capture。
普通点击执行 seek，改变位置的拖动才暂停正在播放的媒体，结束或取消时释放自己持有的暂停。
持续进度条模式（`persistent_progress`）独立挂载在 `AutoHide` 之外的视口最底部，仅在控制栏隐藏且非空闲时以贴底细条（默认 4px）显示；章节标记默认与进度轨道配色区分，`triangle` 样式在轨道上下绘制对称等腰三角形。
[布局、AutoHide、Tooltip 与 seek](details/PLAYER_CONTROLS.md)

## 配置和对外接口热更新

界面语言偏好使用 `core.locale`。应用在设置和主界面的共同祖先提供语言环境。分类、分组和控件用稳定标识保存状态。[语言包约定](details/LOCALIZATION.md)

内置 `core.*` 与 `player.*` 全量 Schema 由 `player/src/config_schema.lua` 注册，默认值与
现有播放器基线等价。`PlayerThemeConfigBridge` 仅响应喂入 `PlayerThemeData` 的配置键变更并
派生新不可变主题实例；`Main` 与 `DefaultApp` 分别通过 `ConfigWatch` 精准监听
`player.layout.scale` 与 `player.auto_hide.*`，不重建无关子树也不重跑 Define。

完整设置面板由 `player/src/settings_panel.lua` 承载：左侧分类导航涵盖内置分类及动态
`Extensions` 扩展分区并复用通用 `Collapsible` 折叠子组与内容区卡片；右侧基于 `Scrollbar` +
`SingleChildScrollView` 复用统一设置行壳层（含 `TextField` 内联输入、`Dropdown`、`SegmentedButton`、
带悬停数值预览的 `Slider` 以及 `MaterialTooltip` 描述提示）；
默认采用显式“保存并应用”工作流（含未保存关闭确认、`Discard`、`Reset Category`、`Reset All`
确认、`restart_required` 提示与 `ESC` 处理），可通过右侧设置按钮或 `elxosc-settings`
脚本消息打开，打开期间暂停 `AutoHide` 便于实时预览，关闭后完整释放订阅与滚动状态。
[数据更新规则](details/PLAYER_STATE.md#配置和对外接口热更新)

### 当前状态传播

`PlayerStore` 替换 `PlayerSnapshot`，`PlayerScope` 将变化传入 PlayerProvider。
消费者可订阅自己需要的字段。
[状态传播与局部重建](details/PLAYER_STATE.md#当前状态传播)

## Page/Route/Navigator

应用或扩展可以在 WindowLayer 挂载 Navigator，通过 `push`、`pop` 和 `set_pages` 管理页面。
宿主在有可处理返回的目标时接管 ESC。
[逻辑导航](details/NAVIGATION.md#逻辑导航) · [按键接线](INPUT.md#输入-section-分区)

### 开发 Demo

开发入口用 Define 贡献 WindowLayer 内容和 `player.controls.extension_popup` 快捷弹出栏入口按钮。
[组装及关闭行为](details/PLAYER_CONTROLS.md#开发-demo) · [验证入口](../../test/README.md#demo-navigation)

## 逻辑 Overlay 与未来 host layers

DefaultApp 的 Entry 共用一个 Theatre，生产 App 持有一套内容 presenter。
[Entry 资格](details/NAVIGATION.md#overlayentry-与-theatre) · [宿主呈现](HOST.md#多层-overlay) ·
[路线图](ROADMAP.md#逻辑页面与-host-layers)

## 回归要求

验证生产 Slot、Main 与 Extension 的独立生命周期、页面返回和媒体控制。涉及宿主的行为另有
真实进程覆盖。[应用、输入和呈现](details/VALIDATION.md#应用输入和呈现)
