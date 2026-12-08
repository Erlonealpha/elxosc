# 播放器快照、订阅与数据更新

本页记录媒体状态和对外数据接口的更新链路。[播放器方向](../PLAYER.md#配置和对外接口热更新) · [状态实现](../../../player/src/context.lua)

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

## 当前状态传播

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
`MpPlayerContext` 校验并映射 mpv 属性，dispose 时取消观察并释放异步 adapter 和 timer。
`MpDefine` 可以把同一个 Store 暴露给扩展。[宿主包与订阅](DEFINE.md#宿主包与订阅)

Store 以替换 Snapshot 表达状态变化，保留调用方数据。订阅按注册顺序通知，返回可幂等
`dispose()` 的句柄。PlayerScope 挂载时订阅 Store，通过 PlayerProvider 向依赖者传播
替换后的快照，并在 State dispose 时释放订阅。宿主观察器和扩展订阅由各自的所有者清理。
`PlayerStore:patch(overrides)` 供宿主批次观察器和生命周期事件在 Store 内部快照上提交增量
字段更新，在校验并深拷贝传入覆盖值的同时复用未变更的私有只读子表；公开 `PlayerSnapshot:copy()`
仍保持独立拷贝与能力复验语义。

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
`maybe_of()` 在该情况下返回 nil。[Provider 生命周期](WIDGET_RUNTIME.md#buildcontextprovider-与播放器状态)

## 局部选择与重建

`DefaultAppState` 的 `main_entry` 不再对 `PlayerProvider` 建立整份快照依赖；仅在顶栏唤醒为
`'auto'` 且未显式覆盖时通过 `PlayerSelector` 订阅由 `fullscreen`、`border`、`title_bar` 派生的
布尔可见性。`Main` 壳层选择器不再包含 `cache_state` 和 `seekable_ranges`，连续播放进度或缓冲
区间推进不会重建 `AutoHide` 与 `PlayerLayout`。

高频播放进度和缓冲范围通过 `PlayerStore:channel(name)` 提供的内部只读通道（`progress` 与
`timeline`）共享单次派生与等价比较，并对齐同一次提交的 `media_generation` 与单调发布序号。
`Timeline` 与常驻进度条通过 `PlayerChannelBuilder` 订阅通道，左右 `PlayerTimeDisplay` 订阅
`progress` 通道且仅在格式化后的显示文本变化时触发 `set_state` 重建，保留本地点击 toggle。
内部通道与 `PlayerSelector` 的订阅均在 Store 替换和组件 dispose 时幂等释放；手动无 Store 的
`PlayerProvider` 保持完整快照回退，不绕过 `PlayerSnapshot` 的只读与复制保护。

`PlayerProviderElement` 区分完整 snapshot 与 store-only 依赖。store-only 目标只在 Store
更换时因 Provider 通知重建；builder 进行完整 Provider 查询时升级为完整依赖，卸载时按常规
InheritedElement 生命周期清理登记。面向扩展的公共通道 API 当前尚未公开，扩展仍通过
`player.get_snapshot()` 与 `player.on_update()` 读取只读快照。
