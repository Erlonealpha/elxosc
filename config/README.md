# Configuration System (`config/`)

`config/` owns the host-independent configuration data and management layers.
`require 'config'` collects the core schema, backend, registry, and store APIs
with zero `mp` and zero UI/Widget dependencies.

- `src/schema.lua`: `ConfigItem` scalar schemas (`boolean`, `number`, `string`,
  `enum`, `color`), value validation/normalization, transparent pure-data `meta`
  slot, and `can_write(item, actor, layer)` access policy guard (`public`,
  `owner`, `readonly`).
- `src/backend.lua`: pluggable `ConfigBackend` persistence interface and
  in-memory `MemoryBackend`.
- `src/registry.lua`: `ConfigRegistry` with two-phase raw ingestion, Define
  registration rollback marks, irreversible `seal()`, and unknown-key warning
  diagnostics.
- `src/store.lua`: `ConfigStore` with 5-layer precedence (`default < file <
  script_opts < user < transient`), transactional `batch()`, tiered and
  source-filtered listeners (`internal -> ui -> extension`), `reset` /
  `reset_namespace` / `reset_all`, dirty tracking, and explicit `save()` /
  `discard_unsaved()`.
- `src/scope.lua`: user-layer `ConfigScope`, `ConfigProvider`, and `ConfigWatch`
  (targeted key/prefix UI rebuilds with automatic dispose cleanup; depends on
  `widgets` only, zero `mp`, zero Material).
- `src/settings.lua`: user-layer semi-embedded metadata resolver
  (`resolve_descriptor`, detachable `ignore_item_meta`, external `descriptors`,
  `visible_when`), unified `settings_row_shell`, default type-to-control
  mapping, `key_overrides`/`control_overrides`, and explicit `build_action_bar`
  (`Save`/`Discard`/`Reset`).

`package_catalog.collect()` lists all static `config` packages. Host `.conf`
persistence and Define scoped `config` facade live in `host/`.
