# 界面语言与资源域

## 匹配规则

`foundation.Locale(tag)` 接受 2 或 3 个 ASCII 字母的语言、可选的四字母文字系统及可选的两字母或三数字地区。
允许下划线作分隔符。规范化后以连字符连接，依次用小写、首字母大写、大写。`auto` 是偏好值，交给宿主解释。

| 请求 | 按键查找顺序（默认回退语言为英文） |
| --- | --- |
| `fr_CA` | fr-CA → fr → en |
| `zh` | zh → zh-Hans → en |
| `zh-CN`、`zh-SG` | 原标签 → zh-Hans → zh → en |
| `zh-TW`、`zh-HK`、`zh-MO` | 原标签 → zh-Hant → zh → en |
| `zh-Hant-CN` | zh-Hant-CN → zh-Hant → zh → en |
| `sr-Latn-RS` | sr-Latn-RS → sr-Latn → sr → en |

先查精确标签，再查文字系统、基础语言。仅当中文标签省略文字系统时推导简繁，其他中文地区默认简体。
每个候选先查用户覆盖，再查相同语言的随附资源。最后补入域的基准语言与英文，按首次出现去重。

## Widget 环境

`LocalizationsDelegate` 拥有一个资源域的多语言消息表和基准语言。基准表定义可翻译键与参数集合。
`{count}` 等具名参数可以调序和重复。`{{` 与 `}}` 表示字面花括号。参数作为文本一次插入。
空译文、括号错误或参数集合有差异时逐键回退。开发者声明错误在注册时报告。

`Localizations` 向子树提供语言和代理表。`of(context)` 建立依赖，`read(context)` 只读一次。
局部覆盖通过嵌套环境实现。等价语言和相同代理复用依赖，换语言或替换代理会通知消费者。
`MaterialLocalizations.of(context)` 与动态查找共用同一域。应用在 build 中取得当前文案，布局和绘制沿原管线更新。

同一组件查多条文案时，在 build 中取一次 `local tr = PlayerLocalizations.translator(context)`，
再调用 `tr(key, args?, fallback?)`。Material 和扩展分别用 `MaterialLocalizations.translator(context)`、
`i18n.translator(context)`。自定义域可用 `Localizations.of(context):translator(domain)`。
翻译函数绑定当前语言和该域的资源，复用查找顺序；插值参数和缺键时的字面回退每次调用单独处理。
函数不保留 BuildContext，切换语言后在新一轮 build 重新获取。异步通知在送达时查询当前偏好。

同一代理按 Locale 实例复用有序资源表。查找时先走完整的域内候选链（含该域的基准语言和英文）。
缺域或整条链都没有这个键时，优先返回调用方传入的字面 fallback，再按需调用
`translator(domain, default)` 的备用翻译函数，最后返回键名。播放器和 Material 用内置英文作为备用函数，
使只提供部分键的自定义代理也能补齐带参数的消息。扩展使用自己声明的基准资源。

## 语言包约定

[安装、翻译与扩展示例](../../../locales/README.md) · [英文基准键表](../../../locales/en.json)

启动时，自动模式先使用有效的 `mpvnet.language` 标签，再按 `LC_ALL`、`LC_MESSAGES`、`LANG`
取第一个非空环境变量，去掉编码和修饰符。若无法解析（如 `C.UTF-8`），使用英文。
手动设置的 `core.locale` 标签优先。播放器只在启动时读目录；运行时切换复用已加载的资源。

播放器从 `~~/elxosc-locales` 读取 UTF-8 JSON 文件。文件名形如 `zh-Hans.json`，与 `locale` 规范化后相同。
`version` 为 1，`name` 为语言自称，`messages` 按域、键、译文组织。单文件上限 1 MiB。每个标签一份有效文件，冲突时跳过该组。
相同对象成员名应唯一，重名采用宿主 JSON 解析结果。保留用户偏好，文件失效时仍按上表逐键回退。

```json
{"version":1,"locale":"zh-Hans","name":"简体中文","messages":{"player":{"controls.settings":"偏好设置"}}}
```

## 扩展初始化

Define 的受保护包 `i18n` 按 scope 固定域 `extension.<scope>`。当前 payload 只能注册一次，资源跟随 payload 提交或回滚。
`inspect(tag)` 在注册后返回该精确标签的副本：file_exists、exists（本域）、covered、invalid、missing。
在 build 中用 `translate(context, key, args?, fallback?)` 订阅当前语言。切换时保留扩展状态，不重跑 payload。
扩展更新时随附新键在内存补齐，不写入用户文件。

例如在 build 中返回 `Localizations.of(context):override(Locale('fr'), child)`，只有该子树使用法语。
回调复用 build 中取得的文案或翻译函数。异步下载的完成提示在通知时读取最新偏好。

## 回归要求

同域复用、换语言或替换代理、局部覆盖、旧回调、参数变化、缺域和缺键都应与单次查找一致。
命中译文时不预先格式化英文回退。

设置行按最长标签测量等宽分段（含选中时的粗体和内边距）。自动模式下即使只有一项过长，
所需总宽超过控件区预算时也应使用下拉框。显式指定的控件保持原样。

覆盖规范化、非法标签、简繁与地区、独立根与嵌套、占位符校验、源模块身份和卸载。
应用集成覆盖空目录与冲突组、切换后保存和放弃、扩展初始化失败重试和升级时个人译文优先。
