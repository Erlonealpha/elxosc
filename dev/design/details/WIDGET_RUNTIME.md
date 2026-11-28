# Widget 运行时与 Binding

本页记录 Widget、Element 与 BuildOwner 的生命周期、错误边界和上下文访问规则。[Widget 方向](../WIDGETS.md)

## Flutter runtime 对齐

运行时采用 Flutter-style concrete Binding singleton 加 owner scope 拓扑：

```text
Lua runtime / host isolate
└── WidgetsBinding composition（一个 concrete instance）
    ├── SchedulerBinding role
    ├── RendererBinding role
    ├── PaintingBinding role
    └── attached owner scopes
        ├── BuildOwner → BuildScope → Element tree
        │              └── PipelineOwner → RenderObject tree → Canvas
        └── BuildOwner → BuildScope → Element tree
                       └── PipelineOwner → RenderObject tree → Canvas
```

`BuildOwner` 管 dirty Element、BuildScope、inactive/finalize 和 GlobalKey registry；
`PipelineOwner` 是现有 `RenderOwner` 的规范名称，迁移期两个入口返回同一 class object；
`PaintingContext` 是 RenderObject 到 Canvas 的最小绘制上下文，不是 Layer tree。Binding
composition 只初始化一次；多树通过 `WidgetsBinding:attach()` 创建各自的 BuildOwner、
PipelineOwner 和 root Element，不复制第二套 Binding。

PaintingBinding/SchedulerBinding/RendererBinding 当前在函数内引用具体 WidgetsBinding，
这是 role 到 concrete composition 的接线，不能因模块命名或分区改变而复制
Binding singleton。

## Widget 不可变

Widget 是轻量描述，不负责布局与绘制，也不在 mount 后修改自己的 child 或
options。构造器应复制/规范化 caller options；运行时变化放进 State 或 RenderObject
的明确 setter。

`Widget.can_update(old, new)` 以运行时类和 key 判断复用。相同类/等 key 保留
Element、State 和 RenderObject；key 改变或类型改变则重建对应实例。

## Element 生命周期

Element 负责：

1. mount Widget 并创建子 Element/RenderObject；
2. 在 rebuild 中按类型和 key reconciliation；
3. 将 RenderObject 子节点收集到正确父节点；
4. 更新 Inherited 依赖和 ParentData；
5. unmount 时调用 State.dispose 并断开运行时资源。

State 的 `init_state` 只在首次挂载调用，`set_state` 只包裹状态修改并将 element
加入 build 队列，`dispose` 必须释放 controller、ticker 和宿主订阅。State 不应在
build 中反复注册一次性宿主资源。

## BuildOwner、BuildScope 与 Binding

`BuildOwner` 是 Widget tree owner。它按 `BuildScope` 对 dirty Element 去重，以 depth 顺序
flush，并在每个 build pass 结束时处理 inactive Element 的 `finalize_tree()`。parent
rebuild 已经更新的 child 不得在同一 frame 重复 build。`WidgetsBinding` 是 Flutter-style
concrete singleton；每次 `WidgetsBinding:attach()` 创建一个 `WidgetTree` handle，handle
持有自己的 BuildOwner、root Element 和 RenderOwner/PipelineOwner。旧 `WidgetBinding`
入口仍是同一 class object，但直接构造应迁移到 `ensure_initialized():attach()`。

Element 的 runtime 生命周期允许：

```text
active → inactive → active
                 ↘ finalize → unmounted
```

当前只提供 inactive/finalize 基础语义，不宣称 GlobalKey 跨父节点 reparent。不同
tree handle 不得共享 dirty queue、BuildOwner、PipelineOwner、GlobalKey registry 或 root
frame state；它们共享 concrete Binding composition。App shutdown 只释放自己的 tree/owner，
不自动 dispose 共享 Binding。

BuildOwner 内部树查询缓存只保存遍历目标；mount/unmount、activate/deactivate 和
child-order 变化立即清空目标引用。cache 容器由消费者持有，owner 弱持有，不能因
隐藏或等待下一次查询延长已卸载 Element 的寿命。键盘能力和 AutoHide policy 的
判断仍实时调用 State 方法，不能缓存判定结果。

dispose/finalize 在 BuildOwner 的锁定阶段执行；该阶段的 `set_state`、dirty scheduling、
直接 rebuild 和 root update 必须在产生副作用前报错。异常仍释放 State resources、
GlobalKey 和 Element/tree 引用，锁定状态在异常后恢复。已卸载 State 的 `set_state`
继续返回 false。`WidgetsBinding.shutdown()` 是显式 runtime 结束入口：清理 attached
trees 并释放 singleton registry；App shutdown 仍只结束自己的 owner scope。

`WidgetTree` 释放自己创建的 PipelineOwner；调用方注入的 PipelineOwner/Scheduler 由
调用方释放。Binding 不接管 host timer、presenter 或输入 section。

`WidgetsApp` 通过 `DisplayScope` 传递显示快照，通过 `DefaultTextStyle` 提供默认样式。
`Text` 省略 style 时读取该默认值。播放器在外层显式注入主题、状态和受控动作。
[播放器应用构成](../PLAYER.md#应用构成)

## Builder contract

Builder 回调按语义分为三类，不提供接受任意参数的统一回调：

1. `ContextBuilder`：`BuildContext -> Widget?`，由 `Page` 和 `OverlayEntry` 使用，只能在
   active mounted Element 的 build 阶段执行；
2. `SlotBuilder`：`(Widget|Widget[]|nil, opts) -> Widget?`，由 `SlotSpec` 在 seal 后的
   `CompositionAssembler` 阶段执行，此时不能读取 mounted context 或 Provider；
3. `StatelessWidget:build` / `State:build`：由 Element rebuild 管线调用，使用同一个
   `Widget|nil` 返回值边界。

`lib/src/widgets/builder.lua` 提供 `call_context`、`validate_context` 和 `validate_result`；
`define/src/builder.lua` 复用校验并提供 `call_slot`。它们只负责 callback/context/result 的边界验证，不持有 Widget tree 或
host 状态。nil 表示空子树；其他返回值在所属边界报 `TypeError`。Builder 抛出的原始错误
保持不变；失败 mount/rebuild 由 Element 的既有部分树清理和后续恢复语义处理。BuildScope
对重复 dirty 通知去重，因此同一 Entry 的多次 invalidation 在一次 flush 中只执行一次
builder。Builder 不得在 build 中注册一次性 host observer、修改 mounted Widget 或执行
Define source reload。

Overlay 与 Route 的完成通知在 finalize 释放锁后执行。[完成顺序](NAVIGATION.md#完成通知)

## Key identity

Key 层级位于 `lib/src/foundation/key.lua`：`Key → LocalKey → ValueKey/UniqueKey`；
`ObjectKey` 和 `GlobalKey` 由 `lib/src/widgets/key.lua` 扩展。LocalKey 只要求同一父 Element
的直接 children 唯一；重复 LocalKey 产生 BuildOwner diagnostic。GlobalKey 在一个
BuildOwner 内注册、查找和检测重复，unmount/finalize 后清理 stale entry。

Key 只用于 Widget/Element reconciliation。Define Slot 的 contribution identity、append
顺序和 priority 与 Widget.key 分离，Slot 不得覆盖 Widget.key。

## BuildContext、Provider 与播放器状态

当前 `BuildContext` 是 `Element` 的类型别名，并支持基于精确运行时 class identity 的
InheritedWidget 查询：监听式 `depend_on_inherited_widget_of_exact_type()` 和非监听式
`get_inherited_widget_of_exact_type()`。`lib/src/widgets/provider.lua` 在此基础上提供稳定的
`Provider.of(context)` / `Provider.maybe_of(context)` 入口；具体 Provider 可以通过
`SomeProvider.of(context)` 和 `SomeProvider.maybe_of(context)` 查询最近的同类祖先。

监听式查询只允许在 `build()` 或 `did_change_dependencies()` 中使用。`read()` 和
`maybe_read()` 在已挂载且未进入 dispose 的 context 中读取最近同类祖先，不建立依赖，
适合 `init_state` 和事件回调。查询返回 Provider Widget。State 首次挂载和已有依赖变化
都会经过 `did_change_dependencies()`，后续更新进入正常 build/dirty 管线。
[播放器状态传播](PLAYER_STATE.md#当前状态传播)
