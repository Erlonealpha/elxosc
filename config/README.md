# Configuration System (`config/`)

The UI layer accepts a `localize(item, merged, external)` resolver after descriptor
merging. It operates on presentation data. Groups use `group_id` or the original
group name for identity, ordering and fold state. Without either, a standalone
`group_key` is qualified by the default group (including the extension scope).
The [player resolver](../locales/README.md#扩展初始化和升级)
supports `label_key`, `description_key`, `group_key`, `choice_keys` and an optional
`locale_domain`. External literals override implicit and embedded translation keys.

`config/` owns the host-independent configuration data and management layers.
`require 'config'` collects the core schema, backend, registry, and store APIs
with zero `mp` and zero UI/Widget dependencies.

- `src/schema.lua`: `ConfigItem` scalar schemas (`boolean`, `number`, `string`,
  `enum`, `color`), explicit `namespace` / `name` / `key` / `aliases` separation
  (with backward-compatible single-`key` splitting), optional per-item `storage`
  override, value validation/normalization, transparent pure-data `meta` slot,
  and `can_write(item, actor, layer)` access policy guard (`public`, `owner`,
  `readonly`).
- `src/backend.lua`: pluggable `ConfigBackend` persistence interface
  (`is_backend` duck-type support for custom `load`/`save` tables) and in-memory
  `MemoryBackend`.
- `src/registry.lua`: `ConfigRegistry` with two-phase per-storage-slot
  `pending_raw` ingestion, Define registration rollback marks, irreversible
  `seal()`, and unknown-key warning diagnostics.
- `src/store.lua`: `ConfigStore` with 5-layer precedence (`default < file <
  script_opts < user < transient`), path-free scope-level storage routing
  (`mount_storage`, longest-prefix matching, `key_mode = 'full' | 'relative' | 'name'`,
  `ignore_unknown`, `writable`), transactional `batch()` and Define rollback
  transactions, tiered and source-filtered listeners (`internal -> ui -> extension`),
  `reset` / `reset_namespace` / `reset_all`, dirty tracking, and on-demand or
  targeted `save(options?)` (with per-backend partial-failure isolation) /
  `discard_unsaved()`.
- `src/scope.lua`: user-layer `ConfigScope`, `ConfigProvider`, and `ConfigWatch`
  (targeted key/prefix UI rebuilds with automatic dispose cleanup; depends on
  `widgets` only, zero `mp`, zero Material).
- `src/settings.lua`: user-layer semi-embedded metadata resolver
  (`resolve_descriptor`, detachable `ignore_item_meta`, external `descriptors`,
  `visible_when`, `choice_labels`, `choice_descriptions`), unified
  `settings_row_shell` (single-line ellipsis subtitle + `MaterialTooltip` hover
  description), default type-to-control mapping (`Switch`, hover-preview `Slider`,
  `TextField` inline string & unbounded-number editors, `Dropdown`, and
  `SegmentedButton`), `key_overrides`/`control_overrides`, and explicit
  `build_action_bar` (`Save`/`Discard`/`Reset`).

`package_catalog.collect()` lists all static `config` packages. Host `.conf`
persistence and Define scoped `config` facade live in `host/`.

Each Define attempt owns an outer transaction. Nested batches buffer notifications;
rollback restores every layer and the persistence baseline. Validate the complete
storage routes before publishing the candidate. New keys may use the default or a
new mount, without redirecting existing keys. Commit delivers coalesced changes
after publication. During the attempt `save` returns a failure without backend I/O.
See the [Define transaction](../dev/design/details/DEFINE.md#会话与事务).
