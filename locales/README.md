# elxosc 界面语言与语言包

在 **设置 → 外观与主题 → 界面语言**（Settings → Appearance & Theme → Interface Language）
选择语言，立即预览。点击“保存并应用”保留选择；点击“放弃”恢复上次保存的设置。
英文和简体中文随播放器提供，无需安装文件。也可在 `~~/script-opts/elxosc.conf` 中设置
`core.locale=zh-Hans`、`core.locale=en` 或 `core.locale=auto`。此选项只改变 elxosc 界面，
不修改 mpv.net 菜单语言、音轨或字幕偏好。
“自动”在启动时优先读取 `mpvnet.language` 明确指定的语言标签。若为 `system` 或没有有效标签，
则按 `LC_ALL`、`LC_MESSAGES`、`LANG` 的顺序取第一个非空环境变量，忽略编码和修饰符。
例如 `zh_CN.UTF-8` 会匹配简体中文；只有 `C.UTF-8` 或没有这些变量时会使用英文。
Windows 的桌面语言不一定出现在这些变量中，此时可以手动选择“简体中文”。

## 安装和恢复

1. 在 mpv 配置目录下创建 `elxosc-locales` 文件夹。mpv 将其写作 `~~/elxosc-locales`，
   便携版通常对应 `portable_config/elxosc-locales`。
2. 将需要的 JSON 文件直接放入该文件夹。已有同语言文件时，合并需要的键，保留自己的其他译文。
3. 重新启动播放器，再从设置中选择语言。添加、修改或删除文件都需要重新启动；
   在已发现的语言间切换不需要重启。

| 文件 | 用途 |
| --- | --- |
| [zh-Hans.json](zh-Hans.json) | 将简中设置按钮提示改成“偏好设置”。标题仍用内置的“设置”，语言列表中只有一个简体中文。 |
| [fr.json](fr.json) | 增加 Français，演示如何同时翻译按钮、未保存计数和示例扩展。它只翻译少数条目。 |
| [en.json](en.json) | 完整英文键表，供翻译时复制。内置英文无需此文件。 |

删除单个键即可恢复该键的默认译文。移除自装语言包后，保存过的标签仍会显示在列表中并标为不可用。
此时按键回退，重装后会恢复；也可选择另一种语言并保存。

## 制作或更新语言包

复制英文键表，修改文件名、`locale` 和语言自称 `name`，例如 `fr-CA.json`、`fr-CA` 和 `Français (Canada)`。
保留 `version: 1`。文件为 UTF-8 JSON 对象，最大 1 MiB。只保留确实要覆盖的条目，避免用英文覆盖已有译文。

- `messages` 按域分组：`material` 是通用操作和设置状态，`player` 是播放器界面，
  `extension.<scope>` 是扩展自己的键。域内使用扁平键，点号是键名的一部分。仅翻译值。
- 例如 `settings.unsaved` 中的 `{count}` 必须保留。参数名区分大小写，可重复或调序；
  `{{` 和 `}}` 表示字面花括号。空白、类型错误、未知键和不兼容的参数仅影响对应条目。
- 每个键按语言逐级查找。例如 `fr-CA → fr → en`，每一级先查用户包，再查该语言的随附译文。
  中文匹配和扩展回退详见[匹配规则](../dev/design/details/LOCALIZATION.md#匹配规则)。
- 看不到新语言时，检查 mpv 日志中的 `elxosc:` 警告。文件名须与包内标签一致；
  `fr_CA.json` 和 `fr-CA.json` 同时有效时，两者都会被跳过。保留一份后重启。
  损坏文件、未知版本或没有有效资源域的文件会被跳过。不要在同一对象中重复成员名。

## 扩展初始化和升级

以下代码写在 scope 为 `demo` 的 Define payload 内。扩展随版本提供默认词，安装器只需部署扩展。

```lua
local lang = import_as('i18n')
lang.register({
    fallback = 'en',
    locales = {
        en = { open = 'Open', close = 'Close' },
        fr = { open = 'Ouvrir', close = 'Fermer' }
    }
})
local coverage = lang.inspect('fr')

-- 辅助函数只接收翻译函数
local function button_labels(tr)
    return tr('open'), tr('close')
end

-- 在组件的 build(context) 中调用
local function labels_for(context)
    local tr = lang.translator(context)
    return button_labels(tr)
end
```

只取一条文案时也可以写 `lang.translate(context, 'open')`。多条文案共用 `tr(key, args?, fallback?)`，
例如 `tr('open', nil, 'Open')`。只有在整个扩展域（包括基准语言）都找不到该键时才会使用字面备用文案。
翻译函数绑定取得它时的语言和扩展域，可直接传给子函数或本次构建的回调。
语言变化后，在下一次 build 中重新取得 `tr`。不要把它存为全局变量或在初始化时固定下来。

注册只能在当前 payload 中成功一次，失败的 payload 回滚后可以重试。注册后，`inspect(tag)`
返回指定标签的快照：`file_exists` 表示存在有效包，`exists` 表示存在本域（可以为空），
`covered`、`missing`、`invalid` 分别列出有效覆盖、缺失、无效的键。统计不含回退译文。
安装示例法语包后，`open` 显示用户的 “Ouvrir la démo”，新增的 `close` 显示扩展的 “Fermer”。
合并在内存中完成，升级不会改写用户 JSON。运行时切换语言会更新依赖组件，不会重跑初始化。

扩展配置项可在 `meta` 中写 `{ label = 'Open', label_key = 'open', group_id = 'demo.tools', group = 'Tools' }`。
`ext.demo.*` 默认查 `extension.demo`。还可指定 `description_key`、`group_key` 和按原始选项值索引的
`choice_keys`。只提供字面文案的旧扩展可继续使用。局部语言覆盖见[语言环境](../dev/design/details/LOCALIZATION.md#widget-环境)。
