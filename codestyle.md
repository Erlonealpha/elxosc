# Lua 与 EmmyLua 代码风格

## 项目约束

- 使用四空格缩进、单引号字符串、展开的函数和控制块。相关导入、类型和字段用空行分组，
  文件末尾留一个换行，清理行尾空格。
- 优先声明局部名称。先用 `local widget_mod = require 'src.widgets.framework'` 取得模块，
  再从模块提取所需成员。命名函数使用 `function` 声明。较长的条件按逻辑分行，相关性弱的字段
  分开赋值。单个表或长字符串参数可用 Lua 的字面量调用语法。
- 文件按描述、namespace/using、模块导入、局部变量、模块声明、正文和模块返回组织。
- 构造器保留调用方 options，使用新建的 config 或浅副本处理默认值。Widget 字段保存
  声明式配置，副作用进入事件或 State 生命周期。[Widget 不可变](dev/design/WIDGETS.md#widget-不可变)

## 类型命名

- 生产文件用 `---@namespace elxosc` 声明所属命名空间。引用用 `---@using elxosc`
  及适用的 `---@using elxosc.<owner>`。用可明确解析的短类型名，冲突时加 owner 前缀。
- 模块表类型为 `elxosc.mod.<canonical require>`。例如
  `---@class mod.src.material.slider` 指向 `elxosc.mod.src.material.slider`。
  实例、Options 和 alias 属于各自 namespace，例如 `elxosc.material.Slider`。
  运行时路径仍是 `src.material.slider`，Define 短包名是 `material.slider`。
- collector 显式描述实际导出字段并保留类型与对象身份。完整重导出可以继承来源模块类型，
  选取部分成员时逐项声明。`init.lua` 单向转出 collector，沿用同一模块类型。带 loader
  的扩展包用 `DefinePackage<T>` 描述，导出类型可以用 `&` 组合。
  [运行时包入口](dev/design/details/MODULE_LOADING.md#模块加载) · [扩展类型提示](meta/README.md)

## 类、参数与诊断

- 每个 `std.class.new` 声明实际父类、自己的实例字段和返回 `self` 的构造器 overload。
  接收 options 时单列 `_TypeNameOptions`，字段可选性按真实默认行为声明。类与 Options
  的注释块间留空行。`__init` 补充参数类型。[参考实现](lib/src/material/slider.lua)
- 独立 `elxlibs.dataclass` 值类型声明 `dataclass.Object` 基类、实例字段和构造 overload。
  在 `dataclass.finish` 之前定义自定义 hooks 和 operators，使用 dataclass 的继承与类型
  守卫，保持和 std 反射的边界。[参考实现](lib/src/foundation/color.lua)
- 类型覆盖字段、转换、参数、返回值和导出。签名相同的 override 或可由调用位置确定类型
  的回调可沿用已有注解。参数或返回值相关的成功与失败分支可用 `@return_overload`，
  泛型和 `Partial<T>` 用于表达实际契约。类型强转限于工具无法推断且已核实的类型。
  通过 namespace 可解析的类名直接使用。保持实际类型和签名，避免以 `any` 或伪造的
  可调用类型掩盖诊断。
- 重复使用的字面量联合用具名 alias，逐行写候选并用单引号。闭合集合保持有限成员。
  扩展事件名等开放集合可保留 `string`，并明确扩展边界。运行时输入仍需校验。
- 禁止用文件级诊断屏蔽生产问题。优先补充本地类型，测试桩、第三方接口或已确认的工具
  限制可在相应表达式附近局部抑制并说明原因。
  [注解审阅工具](tools/README.md#annotation-review)

## 按需参考

查看实际类工厂、Options、属性和构造参数的最小示例。
[基础 Widget](lib/src/widgets/repaint_boundary.lua) · [Material Slider](lib/src/material/slider.lua)

EmmyLua 的 `builtin.lua` 和 `global.lua` 内置声明及更多注解示例以其上游为准。
其中 Lua 5.2+ 接口按对应运行时理解，本项目使用 LuaJIT。
[EmmyLua 注解参考](https://github.com/EmmyLuaLs/emmylua-analyzer-rust/blob/main/docs/emmylua_doc/annotations_EN/README.md) ·
[上游许可证](https://github.com/EmmyLuaLs/emmylua-analyzer-rust/blob/main/LICENSE)

框架依赖、公共控件的回归要求和提交检查见 [仓库指南](AGENTS.md)。
