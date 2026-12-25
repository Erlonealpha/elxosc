# Define

The host provides a protected [i18n package](../locales/README.md#扩展初始化和升级).
During a payload, register the scope's defaults once, then inspect exact-tag user
coverage. Failed payloads discard staged resources. A successful retry contributes
only its own declaration. In build, use `local tr = i18n.translator(context)` for
multiple keys or `i18n.translate(context, key)` for a single message. Changing
the locale rebuilds consumers without rerunning the payload.

`define/` owns host-independent initialization and Widget assembly.
`require 'define'` collects the static API. Payloads use scope-bound imports and
bind from DefineSession. Each attempt gets its own protocol closures. Publish an
explicit table with `mod(local_name, exports)` and import another scope's modules
by their [qualified names](../dev/design/details/DEFINE.md#导入与发布).

- `src/session.lua`: phase machine, scopes, successful-first payloads and transactions.
- `src/dependencies.lua`: normalized declarations and required dependency batches.
  [Module versions, lookup and failure isolation](../dev/design/details/DEFINE.md#会话与事务).
- `src/modules.lua`: package descriptors, exact multi-level registration, protection,
  transactional publication and scoped loaders.
- `src/sandbox.lua`: restricted environments and portable chunk loading.
- `src/dsl.lua`, `src/bind.lua`: class factories and initialization bind facade.
  Direct and [deferred bindings](../dev/design/details/DEFINE.md#延迟绑定) share registration order.
- `src/slot.lua`: SlotSpec/Wrap, contributions and fresh CompositionAssembler output.
- `src/order.lua`: grouped append order, named anchors and read-only entry views.
  [Public locations and failure boundaries](../dev/design/details/DEFINE.md#公开位置与局部失败).
- `src/builder.lua`: SlotBuilder/call_slot, reusing framework callback/result validation.

Registration compiles candidates without running them. At the common deadline,
the first successful candidate commits for its scope. The host assembles the sealed contributions into a fresh description
before updating the app root. [Session and assembly](../dev/design/details/DEFINE.md#会话与事务)

`package_catalog.collect()` lists Define's root and runtime sources. Sandbox
`load_chunk` and `new_env` are root members. Use `import_as('define.sandbox')` or
`require 'define.src.sandbox'` for the independent module.
[Import and publish](../dev/design/details/DEFINE.md#导入与发布)

The host provides the default environment and mp/player facades.
[Host transport and defaults](../dev/design/details/DEFINE.md#mpv-传输与默认环境) ·
[Player Slots](../dev/design/PLAYER.md#播放器-slot) · [Editor types](../meta/README.md)
