# CogineLoadout

**面向《魔兽世界》的 [Cogine](https://github.com/garrett-he/Cogine) 框架配置档管理扩展。**

[![CI](https://github.com/garrett-he/CogineLoadout/actions/workflows/ci.yml/badge.svg)](https://github.com/garrett-he/CogineLoadout/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72.svg)](https://www.lua.org/manual/5.1/)
[![Interface](https://badgen.net/badge/Interface/WoW/orange)](./CogineLoadout.toc)

[English](./README.md) · 简体中文

CogineLoadout 将 Cogine 命令集合封装为命名配置档：支持过滤器门禁、前置加载链，
并可在登录或重载界面时自动启用。

## 特性

- **配置档** —— 用名称打包一组 Cogine 命令字符串，支持前置加载链，并在登录或
  `/reload` 时自动加载。
- **过滤器** —— 内置 7 个过滤器（`classes`、`characters`、`instances`、
  `races`、`realms`、`talents`、`expansions`），也可注册自定义过滤器。
- **按角色持久化** —— 手动启用的配置档记录在 `CogineLoadoutDB` 中，并在登录时
  自动重试加载。
- **拦截事件** —— 通过 Cogine 内部事件 `COGINELOADOUT_LOADOUT_LOAD` 在启用前否决。
- **Cogine 命令语法** —— 支持 Cogine 的 `key=value` 参数、带引号的 `if=` 条件以及
  `on=` 游戏事件队列。

## 安装

1. 下载或克隆 [Cogine](https://github.com/garrett-he/Cogine) 和本仓库。
2. 将两个文件夹一起复制到客户端的 `Interface/AddOns` 目录（例如
   `World of Warcraft/_retail_/Interface/AddOns`），并确保文件夹名与各自的
   `.toc` 文件名一致：
   - `Interface/AddOns/Cogine/Cogine.toc`
   - `Interface/AddOns/CogineLoadout/CogineLoadout.toc`
3. 重启游戏或在游戏内输入 `/reload`。本插件声明了 `## Dependencies: Cogine`，
   会在 Cogine 之后自动加载。

使用 `wowpack` 构建的发布压缩包会自动排除 `spec/`、`docs/` 和开发配置文件。

## 快速上手

将下面代码放进你自己的插件（需先声明 `## Dependencies: Cogine`）或其他使用
Cogine 的插件中：

```lua
Cogine_RegisterCommand("say-hi", "Print a greeting", function(args)
    Cogine_PrintInfo("Hello, %s!", tostring(args["name"]))
end)

CogineLoadout_DefineLoadout("common", {
    commands = { "say-hi name=base" },
})

CogineLoadout_DefineLoadout("warrior", {
    filters = { classes = { "WARRIOR" } },
    preload = { "common" },
    commands = {
        "say-hi name=warrior",
        [[say-hi name="checked" if='UnitClass("player") == "Warrior"']],
    },
    autoEnable = true,
})
```

对战士角色加载 `"warrior"` 时，会先执行 `"common"` 前置配置档，再按顺序执行
`say-hi` 命令。第二条命令带有引号包裹的 `if=` 条件：条件为假时只跳过这一条，
不影响后续命令。

如果你的插件直接调用 CogineLoadout API，请在自己的 `.toc` 中同时声明两个依赖：

```text
## Dependencies: Cogine, CogineLoadout
```

## 斜杠命令

通过 Cogine 的 `/cogine` 命令管理配置档：

| 命令                                 | 说明                             |
| ------------------------------------ | -------------------------------- |
| `/cogine loadout`                    | 按字典序列出 `loadout` 子命令。  |
| `/cogine loadout list`               | 列出配置档及启用状态。           |
| `/cogine loadout enable name=<name>` | 启用指定配置档并记入存档。       |
| `/cogine help`                       | 列出所有已注册的 Cogine 命令。   |

`/cogine loadout list` 按名称字典序输出，并以绿色 `Enabled` 或红色 `Disabled`
标识状态。`loadout enable` 要求 `name` 为非空字符串；缺失、`name` 非字符串或
为空串时只打印警告，不触发 `COGINE_ERROR`，也不覆盖 `Cogine_GetLastError()`。

## 配置档字段

| 字段         | 类型    | 说明                                      |
| ------------ | ------- | ----------------------------------------- |
| `filters`    | table   | 过滤器名到参数列表的映射，须全部通过。    |
| `preload`    | table   | 在本配置档之前加载的配置档名称数组。      |
| `commands`   | table   | 配置档启用时按顺序执行的 Cogine 命令串。  |
| `autoEnable` | boolean | 为 `true` 时在登录或重载界面时自动加载。  |

`__enabled` 是 CogineLoadout 在内部浅拷贝上维护的运行时布尔标记，请勿手动设置。

关键行为说明：

- **命令失败与过滤器否决的区别**：过滤器不通过（或被
  `COGINELOADOUT_LOADOUT_LOAD` 监听器否决）时，不执行任何命令，`Load` 返回
  `false`。过滤器和前置加载都通过后，即使个别命令返回 `false`（例如 `if=`
  条件为假或命令未注册）也会继续执行后续命令，最终仍标记为已启用，并额外
  打印一条汇总失败/跳过条数的警告。
- **前置加载循环与失败**：循环依赖或未定义的前置配置档会中止当前配置档加载、
  不标记启用并报 `COGINE_ERROR`。已经加载完成的兄弟前置配置档保持启用（不做
  事务回滚）。
- **`on=` 命令**：通过 `on=` 成功入队即视为本配置档加载阶段完成并标记启用；
  之后游戏事件触发时命令的执行结果不会撤回 `__enabled`。
- **不支持卸载**：`UndefineLoadout` 只删除定义并清除存档中的手动启用标记，不会
  撤销已执行的命令或已注册的 `on=` 队列。

## 内置过滤器

所有过滤器接收参数数组并用 `tContains` 匹配：

| 过滤器       | 参数数组   | 匹配目标                                   |
| ------------ | ---------- | ------------------------------------------ |
| `classes`    | 字符串     | 本地化职业名或英文大写代号。               |
| `characters` | 字符串     | 角色名（`First` 或 `First Last`）。        |
| `instances`  | 字符串     | 副本类型（`party`、`raid` 等）。           |
| `races`      | 字符串     | 本地化种族名。                             |
| `realms`     | 字符串     | 服务器名称。                               |
| `talents`    | 字符串     | 专精名称（客户端支持时）。                 |
| `expansions` | 数字       | 资料片等级数字（如 `11`）。                |

说明：

- `classes` 同时支持 `"Warrior"`（本地化职业名）、`"WARRIOR"`（英文大写代号）以及
  `"战士"` 等本地化名称。
- `characters` 仅在 `UnitName` 第二个返回值是非空字符串时拼成 `"First Last"`；在
  本服务器（第二返回常为 `""`）只匹配 `"First"`，不会产生尾随空格。
- 客户端没有专精 API 或角色未选专精时，`talents` 安全返回 `false`。`expansions`
  的参数应为**数字**（如 `{ 11 }`），而不是字符串 `{ "11" }`。

使用 `CogineLoadout_RegisterFilter` 注册自定义过滤器：

```lua
CogineLoadout_RegisterFilter("has_free_bag_slots", function(args)
    return GetContainerNumFreeSlots(0) > 0
end)
```

过滤器 handler 收到参数数组（为 nil 时传 `{}`），并在 `pcall` 保护下调用。重名或
参数非法会报 `COGINE_ERROR` 并返回 `false`。

## 加载门禁事件

非 `force` 加载前会通过 `Cogine_RaiseEvent` 触发 `COGINELOADOUT_LOADOUT_LOAD`，
参数为 `(loadout, name)`。任一监听器返回**严格的 `false`** 即否决加载；返回 `nil`
不会否决。

```lua
local veto = function(loadout, name)
    if name == "warrior" and IsInInstance() then
        return false
    end
end

Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", veto)
-- 移除监听器：
Cogine_UnregisterEvent("COGINELOADOUT_LOADOUT_LOAD", veto)
```

调用 `CogineLoadout_Load(name, true)` 传入 `force = true` 可跳过该门禁事件（从而
同时跳过过滤器与外部否决），但不会跳过循环检测和未定义名称检查。外部监听器
抛异常会被 `pcall` 捕获并转为 `COGINE_ERROR`，配置档不会加载。

完整的函数契约、Cogine `key=value` 语法规则和边界语义请参阅
[API 参考](./docs/API.md)。

## 开发

### 环境要求

- **Lua 5.1** —— 游戏客户端内置运行时，测试与静态检查均需使用 5.1。
- 通过 LuaRocks 安装 [luacheck](https://github.com/lunarmodules/luacheck) 和
  [busted](https://lunarmodules.github.io/busted/)。
- [just](https://github.com/casey/just)，用于运行任务命令。
- [wowpack](https://github.com/garrett-he/wowpack)（可选，仅 `just build` 打包时
  需要）。

如果默认 `lua` 版本高于 5.1，可先用
[luaver](https://github.com/dhavalkapil/luaver) 切换 Lua 与 LuaRocks 版本：

```sh
luaver use 5.1.5
luaver use-luarocks 3.11.1
```

### 测试定位 Cogine 的顺序

测试会直接加载真实的 Cogine 源码，按以下顺序查找：

1. 环境变量 `COGINE_ROOT`（指向 Cogine 检出目录时生效）。
2. 同级目录 `../Cogine`。
3. 本仓库内的子目录 `Cogine/`（CI 会自动将 `garrett-he/Cogine` 检出到这里）。

### 常用命令

| 命令         | 说明                                      |
| ------------ | ----------------------------------------- |
| `just lint`  | 使用 `luacheck` 做静态检查。              |
| `just test`  | 运行 Busted 测试套件。                    |
| `just check` | 同时运行静态检查和测试。                  |
| `just build` | 使用 `wowpack` 打包发布 zip（可选）。     |

在 Lua 5.1 环境下可用 `busted spec/loadout_spec.lua` 运行单个测试文件。
`just build` 需要 Git 仓库和可用的 `wowpack`，日常开发与测试不需要它。

## 许可证

基于 MIT 许可证发布 —— 详见 [LICENSE](./LICENSE)。
