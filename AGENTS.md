# elxosc Repository Guide

## 1. Mission and source of truth

elxosc is a LuaJIT UI framework for mpv/mpv.net. For a first look, read
[Design overview](dev/design/DESIGN.md). For a specific change, use its
[task index](dev/design/DESIGN.md#按任务查设计) to open the owning section and
module README. For Lua changes, check [code style](codestyle.md) and the required
checks below. Topic pages document the mechanisms and edge cases.
[Detailed design](dev/design/details/README.md)

## 2. Repository map

### Framework layers

`lib/src/` owns the framework. Its collectors live in `lib/`. Each major framework
directory has a README for ownership, public entry points and local invariants.
[Framework layers](dev/design/ARCHITECTURE.md#分区)

### Host, entry points, and support

`player/` owns media state and the default UI. `define/` owns initialization
protocol and assembly. `host/` adapts these to mpv. `main.lua` starts the app.
`demo.lua` exercises framework and application behavior. Lua suites and real-host
fixtures live in `test/`, and development utilities in `tools/`.

## 3. Dependency partitions

- Keep `lib/` independent of player, Define and host. Within production code,
  only `host/`, `main.lua` and `elxlib_load.lua` may load `mp`. Basic widgets are
  independent of Material, which supplies the styled controls and their defaults.
- Use bare, dot-separated require names and keep dependencies acyclic.
  Collectors reexport source members with the same class identity. Applications
  use `player.src.*` and `define.src.*`. [Module loading](dev/design/details/MODULE_LOADING.md#模块加载)

## 4. Non-negotiable framework contracts

- Widgets are immutable descriptions. State and reconciliation update the
  structure. Persistent RenderObject setters distinguish paint dirty from
  layout dirty. Layout returns finite sizes within the input constraints, and
  the parent positions its children. Transforms use finite translations and
  finite positive axis-aligned scales.
- Canvas uses backend-neutral drawing operations. ASS output is static per frame
  and animations use the frame clock. [Rendering contracts](dev/design/RENDERING.md)
- Define is the sole ingress for extension content, during initialization.
  Each scope can commit its first successful payload. Sealed contributions are
  assembled before entering the tree. Runtime state and data updates use the
  existing build and dirty pipelines. [Define protocol](dev/design/HOST.md#define-与扩展内容)

## 5. Coding style and type contracts

Use four spaces, single-quoted strings, expanded bodies and readable module
aliases. Keep changed files free of trailing whitespace, with a final newline.
Use explicit types, keep diagnostic suppressions local, and preserve caller-owned options.
Constructor, namespace and export rules are in [code style](codestyle.md).

## 6. Development workflow

1. Inspect `git status`, the owning design section and module README before
   editing. Treat existing worktree changes as intentional until inspected.
2. Make the smallest coherent change in the owning layer. Define public contract
   changes in the owning design and regression expectations before implementation.
   Update the module entry. Cover applicable behavior, invalid boundaries,
   lifecycle, dirty state and source/collector identity.
3. Review `git diff --check`, `git diff --stat` and `git status --short` before
   committing. Stage only files for the intended change.

## 7. Required checks

Run from the repository root. On first setup, copy `project.conf.tpl` to the
ignored `project.conf` and configure the local executables. Initialize the pinned
test dependency with `git submodule update --init --recursive` when needed.

For Lua edits, format the changed files with `python tools/format_lua.py write`
and verify with `python tools/format_lua.py check`. Both accept explicit file or
directory paths and default to Git changes. For code changes, run the complete
Lua suite and production EmmyLua checks.

```text
luajit test/run.lua
emmylua_check .
```

Production code must pass without diagnostics. Use the documented production scope
when checking it separately. [EmmyLua scope](dev/design/TESTING.md#emmylua)

Run real-host tests for affected host behavior, including loading, presentation,
input, Define wiring and player integration. Select the relevant files or cases.
Use the full real-host suite for broad or unbounded host impact or an explicit
request. Report the scope and the reason for a full run. Use isolated fixtures
and ownership-bounded process cleanup. Never kill mpv by image name. Skip only
when the required host is unavailable. Documentation-only changes use doc review,
link validation and diff checks. Reuse passing results while their scope and inputs
remain valid. [Verification policy](dev/design/TESTING.md#测试范围选择) ·
[Test commands](test/README.md#running) · [Formatting](tools/README.md#lua-formatting)

The pinned `mpv-luatest` submodule owns the shared runner and stub. Keep project
bootstrap and compatibility under `test/`. Verify the dependency independently
and revalidate elxosc before updating its gitlink. [Runner ownership](dev/design/TESTING.md#必跑检查与开发依赖)

## 8. Documentation and commits

Keep ownership, core contracts and support boundaries in the direction pages
under `dev/design/`. Put detailed mechanisms and rationale in `dev/design/details/`
and link them from the owning page. Use `ROADMAP.md` for capability gaps.
For a new major module, add a README, an entry in the owning design, and loading
and collector-identity tests. Verify current behavior against code and tests.

Keep investigations, implementation decisions, and actual commands, versions,
results, failures and untested scope in the local `.plan` work or acceptance
records. Keep the public documentation self-contained. Shared measurements in
`dev/` include methods, versions and limits. Report checks actually run in the
commit or handoff. Update test documentation when its scope, behavior or tools
change.

Use concise conventional commits that identify the affected layer. Keep
credentials, portable user configuration, local environments and unrelated
build output out of commits.
