# 测试与验证

## 测试范围选择

代码变更需要格式检查、完整 Lua suite 和生产 EmmyLua 检查。加载、呈现、输入、Define
接线或播放器集成受影响时，运行对应的真实宿主用例。影响广泛、范围难以界定或用户明确
要求时运行全量 real-host，并记录原因。纯文档改动检查链接、差异和契约。

通过的结果在输入和范围仍有效时可复用。逐次命令、环境和结果记录在交付中。
[运行说明](../../test/README.md#running)

## 必跑检查与开发依赖

从仓库根目录运行。首次使用可从 `project.conf.tpl` 建立本地 `project.conf`，
并初始化 `mpv-luatest` 子模块。

```text
git submodule update --init --recursive
python tools/format_lua.py check
luajit test/run.lua
emmylua_check .
```

`test/run.lua` 负责项目适配，共享 runner、assertion 和 stub 由独立子模块持有。
升级 gitlink 前分别验证子模块和 elxosc。
[测试运行器与依赖](../../test/README.md#running) · [Lua 格式化](../../tools/README.md#lua-formatting)

## Lua suite 与离线职责

离线和 stub 回归覆盖公开行为、非法边界、生命周期、dirty 分类、加载与对象身份。
[分层覆盖](details/VALIDATION.md#lua-suite-与离线职责) ·
[渲染与文本回归](details/VALIDATION.md#渲染与文本回归)

## EmmyLua

生产目录要求零诊断。局部 suppression 用于已说明的工具或测试限制。生产检查、meta
生成一致性和扩展编辑器提示各有验证范围。
[生产范围与命令](../../test/README.md#static-analysis) · [注解规则](../../codestyle.md#类参数与诊断)

## Real host

使用隔离配置、临时 staging 和自有进程清理的 fixture。默认 quiet，先 IPC quit，再由
自有 Job Object 或 process group 兜底。只在必需的宿主不可用时跳过。
真实默认绑定回归使用 mpv 的按键和 section 路径。
Define 协作回归通过独立脚本投递，检查共享回调的实际通知次数，并用播放器输入点击选中的
工具区或快捷弹出栏入口。启动计时应区分首帧提交、消息就绪和扩展帧提交。
[宿主测试命令](../../test/README.md#real-host-python--uv) ·
[真实宿主证据](details/VALIDATION.md#真实宿主与输入证据)

## 文本测量与性能证据边界

文本布局、图像 bounds、帧提交成本和可见显示有不同的证据范围。行为回归验证实际输出与
失效，性能工具按可比场景记录时延和工作量。
[测量与解释](details/VALIDATION.md#文本测量与性能证据边界)
