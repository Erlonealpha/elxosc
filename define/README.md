# Define

`define/` owns host-independent initialization and Widget assembly.
`require 'define'` collects the static API. Payloads use scope-bound imports and
bind from DefineSession.

- `src/session.lua`: phase machine, scopes, successful-first payloads and transactions.
- `src/modules.lua`: package descriptors, exact multi-level registration, protection,
  transactional publication and scoped loaders.
- `src/sandbox.lua`: restricted environments and portable chunk loading.
- `src/dsl.lua`, `src/bind.lua`: class factories and initialization bind facade.
- `src/slot.lua`: SlotSpec/Wrap, contributions and fresh CompositionAssembler output.
- `src/builder.lua`: SlotBuilder/call_slot, reusing framework callback/result validation.

The first successful payload commits for its scope. Failed payloads may retry
before seal. The host assembles the sealed contributions into a fresh description
before updating the app root. [Session and assembly](../dev/design/details/DEFINE.md#会话与事务)

`package_catalog.collect()` lists Define's root and runtime sources. Sandbox
`load_chunk` and `new_env` are root members. Use `import_as('define.sandbox')` or
`require 'define.src.sandbox'` for the independent module.
[Import and publish](../dev/design/details/DEFINE.md#导入与发布)

The host provides the default environment and mp/player facades.
[Host transport and defaults](../dev/design/details/DEFINE.md#mpv-传输与默认环境) ·
[Player Slots](../dev/design/PLAYER.md#播放器-slot) · [Editor types](../meta/README.md)
