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

Main 的时间/进度消费使用 player.src.context.PlayerSelector 和 PlayerProvider 的 Store 身份依赖，
与 Main shell 的其他 snapshot 字段依赖分开。DefaultAppState 持有默认 Main 描述，
时间变化只重建相关 Timeline/时间标签；theme、display、metadata 等仍走原依赖。
selector 自有订阅在 Store replacement 和 dispose 时释放；手动无 Store 的
PlayerProvider 保持完整 snapshot 回退，不绕过 Snapshot 的 readonly/复制保护。

PlayerProviderElement 区分完整 snapshot 与 store-only 依赖。store-only 目标只在 Store
更换时因 Provider 通知重建，selected 值仍由自有 Store 订阅更新；builder 进行完整
Provider 查询时升级为完整依赖。时间标签将此订阅复用到既有 State，保留本地 toggle。
