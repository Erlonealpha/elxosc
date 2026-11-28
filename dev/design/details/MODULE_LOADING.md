# 模块加载、导出与迁移

本页说明运行时模块、collector 和扩展 catalog 的加载与发布规则。[架构与依赖](../ARCHITECTURE.md#依赖规则)

## 模块加载

框架源码统一位于 `lib/src/`。`lib/foundation.lua`、`lib/render.lua` 等每层入口
收集来源成员。`lib/material.lua` 收集框架控件和值类型，扩展默认环境另由宿主选择。

例如 `require('render').RenderStack` 与 `require('src.render.stack').RenderStack`
保持身份。独立源码用 `require 'src.render.stack'` 加载，扩展用 `import_as('render.stack')`。
整合表只公开成员，不附加 `stack` 子模块。
Anchor、Curves 等来源定义的具名值表保持原对象。点分包名表达注册名称，不表示整合表
中的嵌套模块；show/hide 仍只组织来源成员，不影响独立子包可导入性。

`elxlib_load.lua` 与离线入口共享 `lib/module_loader.lua`：`require 'foundation'`
加载公开 collector，`require 'src.foundation.geometry'` 加载源码。
`require 'src/foundation/geometry.lua'` 和显式 `src/widgets/init.lua` 也支持，并映射到
同一 canonical 模块，避免 class 和 Binding singleton 重复。项目代码优先使用点路径。
`src.<layer>.init` 单向转出 collector。`player/init.lua` 与 `define/init.lua` 分别提供
播放器与 Define 的公共入口。各自源码使用 `player.src.*` 和 `define.src.*`，内部 State
和组装助手留在来源模块。
[加载示例](../../../lib/README.md) · [扩展导入](DEFINE.md#导入与发布) · [类型命名](../../../codestyle.md#类型命名)

## 静态导出与 catalog

framework、player 和 Define 的 catalog 显式枚举 runtime source、collector、工具和
字体资源。它们使用 `export` 形成 `{ name, exports }`，无需目录扫描或偶然的加载顺序。
`show/hide` 只筛选声明的来源，整套框架仍可通过登记包导入。
`host.package_catalog.collect()` 合并各层 catalog，`MpDefine` 登记包和 scoped facade。
包登记和默认 builtins 各自独立。`meta/` 提供编辑器声明。[扩展类型提示](../../../meta/README.md)

export 声明浅复制 source 自身字段，忽略元表，支持 string/有限 integer key，保留 false/数组原 key。
show/hide 只对当前来源执行一次；不存在或重复筛选 key 报错。同键同对象/标量可去重，
不同值冲突报错；需要别名时显式构造来源表，整包替换显式声明。get 首次发布目标，
collect 验证全部待发布包后按首次声明顺序发布；失败不发布半成品。重复读取共享 exports
身份，已发布包不可追加或重新筛选。source/metatable 不修改，pairs 次序不保证，包枚举
次序稳定。export 不管理 scope、事务或运行时树。

`require('export')` 提供默认声明上下文；`export.new()` 返回独立上下文，
供每个 collector 和扩展显式使用。上下文的 export/get/collect 是点调用函数；每条
export 返回一次性 show/hide handle，声明其他包不使 handle 失效，替换自身来源后旧
handle 报 RuntimeError。成功发布后释放来源快照，保留普通 exports；collect 每次返回
新 descriptor 容器。render 的同名 normalize helpers 通过显式来源表重命名；Material
只选 Slider/LinearProgressIndicator，完整 helpers 仍可从独立子包导入。
Define collector 输出 sandbox 自身成员
load_chunk/new_env，不再附加 sandbox 子模块；player.PlayerIcons 保留原具名 API。

## 迁移入口对照

旧框架中的播放器和 Define 内容按所有权迁出；以下旧路径已删除，没有运行时 fallback。
公开 collector 和精确子包分别加载，不通过整合表中的嵌套字段访问子模块。

| 原 require / 包名 | 当前 require | Define import_as |
| --- | --- | --- |
| `widget`、`widget.widgets` 及其 `basic`/`layout` 整合 | `widgets`；有样式控件用 `material` | `widgets` / `material` |
| `src.widget.widget`、`widget.widget` | `src.widgets.framework` | `widgets.framework` |
| `src.widget.widgets.text` | `src.widgets.text` | `widgets.text` |
| `src.widget.widgets.slider`、`src.widget.widgets.button` | `src.material.slider`、`src.material.button` | `material.slider`、`material.button` |
| `src.widget.ambient` 的 Display/默认文字 | `src.widgets.ambient` | `widgets.ambient` |
| `src.widget.ambient` 的 Theme | `src.material.theme` | `material.theme` |
| `src.widget.player_context`、`player_context` | `player.src.context` | `player.context` |
| `src.widget.actions` | `player.src.actions` | `player.actions` |
| `src.widget.player.timeline`、`src.render.timeline` | `player.src.timeline`、`player.src.render.timeline` | `player.timeline`、`player.render.timeline` |
| `src.widget.visibility` 的 AutoHide | `player.src.auto_hide` | `player.auto_hide` |
| `src.widget.player.theme` | `player.src.theme` | `player.theme` |
| `extension.define`、`extension.modules`、`extension.sandbox` | `define.src.session`、`define.src.modules`、`define.src.sandbox` | `define.session`、`define.modules`、`define.sandbox` |
| `src.widget.dsl`、`src.widget.bind`、`src.widget.slot` | `define.src.dsl`、`define.src.bind`、`define.src.slot` | `define.dsl`、`define.bind`、`define.slot` |
| `src.widget.builder` 的 ContextBuilder | `src.widgets.builder` | `widgets.builder` |
| `src.widget.builder` 的 SlotBuilder/call_slot | `define.src.builder` | `define.builder` |
| `main_layout` | `player.src.composition` | `player.composition` |

Opacity/Offstage/Visibility 留在 `src.widgets.visibility`。当前 canonical source 的
slash/`.lua`/`init` 拼写仍是受支持的同对象 alias；WidgetBinding/WidgetsBinding、
PipelineOwner/RenderOwner 和 Main/PlayerMain 也保留 class identity alias。
它们与已移除的旧目录入口不同。
