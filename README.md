# CogineLoadout

**Loadout management for the [Cogine](https://github.com/garrett-he/Cogine) framework in World of Warcraft.**

[![CI](https://github.com/garrett-he/CogineLoadout/actions/workflows/ci.yml/badge.svg)](https://github.com/garrett-he/CogineLoadout/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72.svg)](https://www.lua.org/manual/5.1/)
[![Interface](https://badgen.net/badge/Interface/WoW/orange)](./CogineLoadout.toc)

English · [简体中文](./README_zhCN.md)

CogineLoadout turns Cogine command bundles into named loadouts: gated by
filters, chained through preloads and enabled automatically at login.

## Features

- **Loadouts** — group Cogine command strings under a name with preload chains
  and automatic loading on login or UI reload (`/reload`).
- **Filters** — seven built-in filters (`classes`, `characters`, `instances`,
  `races`, `realms`, `talents`, `expansions`) plus custom filter registration.
- **Persistence** — manual enables are remembered per character in
  `CogineLoadoutDB` and retried on login.
- **Veto events** — intercept a load before it runs via
  `COGINELOADOUT_LOADOUT_LOAD` on Cogine's internal event bus.
- **Cogine syntax** — commands support Cogine `key=value` arguments, quoted
  `if=` conditions and `on=` game-event queues.

## Installation

1. Download or clone both
   [Cogine](https://github.com/garrett-he/Cogine) and this repository.
2. Copy both folders into your client's `Interface/AddOns` directory (for
   example `World of Warcraft/_retail_/Interface/AddOns`) and make sure the
   folder names match their `.toc` files:
   - `Interface/AddOns/Cogine/Cogine.toc`
   - `Interface/AddOns/CogineLoadout/CogineLoadout.toc`
3. Restart the game or run `/reload`. CogineLoadout declares
   `## Dependencies: Cogine` and loads after Cogine automatically.

Release archives built with `wowpack` exclude `spec/`, `docs/` and development
configuration files.

## Quick start

Put this in your own add-on after declaring `## Dependencies: Cogine` (or run
equivalent setup from another Cogine add-on):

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

For warriors, loading `"warrior"` first runs the `"common"` preload and then
executes the `say-hi` commands. The second command uses a quoted `if=` condition:
when the condition is false only that one command is skipped.

If your add-on calls CogineLoadout directly, declare both dependencies in its
`.toc` so load order is guaranteed:

```text
## Dependencies: Cogine, CogineLoadout
```

## Slash commands

Loadouts are managed through Cogine's `/cogine` command:

| Command                              | Description                          |
| ------------------------------------ | ------------------------------------ |
| `/cogine loadout`                    | Show sorted loadout subcommands.     |
| `/cogine loadout list`               | List loadouts and enabled status.    |
| `/cogine loadout enable name=<name>` | Enable and remember a loadout.       |
| `/cogine help`                       | List all Cogine commands.            |

`/cogine loadout list` sorts names alphabetically and marks each one as
`Enabled` (green) or `Disabled` (red). `loadout enable` requires a non-empty
string `name`; missing or non-string names print a warning without raising a
`COGINE_ERROR`.

## Loadout fields

| Field        | Type    | Description                                   |
| ------------ | ------- | --------------------------------------------- |
| `filters`    | table   | Filter name to argument list; all must pass.  |
| `preload`    | table   | Loadout names loaded before this one.         |
| `commands`   | table   | Cogine command strings run in array order.    |
| `autoEnable` | boolean | Load at login or UI reload when true.         |

`__enabled` is an internal runtime boolean maintained by CogineLoadout on its
own shallow copy of each definition; do not set it yourself.

Loadout behavior details:

- **Command failures vs. filter vetoes**: if filters reject (or a
  `COGINELOADOUT_LOADOUT_LOAD` listener vetoes) nothing runs and `Load` returns
  `false`. If filters and preloads pass, all commands run even when some return
  `false` (for example an `if=` condition was false or a command is unknown);
  the loadout is marked enabled and one summary warning reports how many
  commands failed or were skipped.
- **Preload cycles and failures**: circular or undefined preloads abort the
  current loadout without enabling it and raise `COGINE_ERROR`. Already loaded
  sibling preloads stay enabled (there is no transaction rollback).
- **`on=` commands**: enqueuing a command for a game event via `on=` counts as
  successful enqueue, so the loadout becomes enabled immediately. When the game
  event later fires and the handler fails, `__enabled` stays `true`.
- **No unload**: `UndefineLoadout` removes the definition and clears its saved
  manual-enable flag, but does not undo commands that already ran or `on=`
  queues already registered.

## Built-in filters

All filters take an array of values and match with `tContains`:

| Filter       | Argument array | Matches                                    |
| ------------ | -------------- | ------------------------------------------ |
| `classes`    | strings        | Localized class name or English token.     |
| `characters` | strings        | Character name (`First` or `First Last`).  |
| `instances`  | strings        | Instance type (`party`, `raid`, etc.).     |
| `races`      | strings        | Localized race name.                       |
| `realms`     | strings        | Realm name.                                |
| `talents`    | strings        | Specialization name (where supported).     |
| `expansions` | numbers        | Numeric expansion level (for example `11`).|

Notes:

- `classes` matches `"Warrior"` (localized name), `"WARRIOR"` (uppercase English
  token) and localized class names such as `"战士"`.
- `characters` uses `"First Last"` only when the second `UnitName` return is a
  non-empty string; on the home realm (where it is often `""`) it matches just
  `"First"` without a trailing space.
- `talents` safely returns `false` on clients without specialization APIs or
  characters without a chosen specialization. `expansions` expects **numbers**
  such as `{ 11 }`, not strings like `{ "11" }`.

Register custom filters with `CogineLoadout_RegisterFilter`:

```lua
CogineLoadout_RegisterFilter("nonempty_bags", function(args)
    return GetContainerNumFreeSlots(0) > 0
end)
```

Filter handlers receive their argument array (or `{}`) and are called under
`pcall`. Duplicate or invalid registrations raise `COGINE_ERROR` and return
`false`.

## Load gate event

`COGINELOADOUT_LOADOUT_LOAD` is raised through `Cogine_RaiseEvent` before a
non-forced load with `(loadout, name)`. Any listener returning **strict `false`**
stops the load; returning `nil` does not veto.

```lua
local veto = function(loadout, name)
    if name == "warrior" and IsInInstance() then
        return false
    end
end

Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", veto)
-- Later, to remove it:
Cogine_UnregisterEvent("COGINELOADOUT_LOADOUT_LOAD", veto)
```

Pass `force = true` to `CogineLoadout_Load(name, true)` to skip this gate event
and filters entirely (cycle detection and undefined-name checks still apply).
Listener exceptions are caught and reported as `COGINE_ERROR` without loading.

For full function contracts, Cogine `key=value` syntax details and edge-case
semantics, see the [API reference](./docs/API.md).

## Development

### Requirements

- **Lua 5.1** — the WoW runtime; run tests and linters on 5.1.
- [luacheck](https://github.com/lunarmodules/luacheck) and
  [busted](https://lunarmodules.github.io/busted/) installed via LuaRocks.
- [just](https://github.com/casey/just) to run task recipes.
- [wowpack](https://github.com/garrett-he/wowpack) (optional, only for release
  packaging via `just build`).

If your default `lua` is newer than 5.1, switch Lua and LuaRocks with
[luaver](https://github.com/dhavalkapil/luaver) before running `just`:

```sh
luaver use 5.1.5
luaver use-luarocks 3.11.1
```

### Locating Cogine for tests

The test suite loads real Cogine libraries from another checkout and searches in
this order:

1. `COGINE_ROOT` environment variable (when set to a Cogine checkout path).
2. Sibling directory `../Cogine` (default for a shared parent folder).
3. Subdirectory `Cogine/` inside this repository (used by CI, which checks out
   `garrett-he/Cogine` there automatically).

### Tasks

| Command      | Description                                       |
| ------------ | ------------------------------------------------- |
| `just lint`  | Static analysis with `luacheck`.                  |
| `just test`  | Run the Busted suite (`spec/*_spec.lua`).          |
| `just check` | Run lint and tests together.                      |
| `just build` | Package a release zip with `wowpack` (optional).  |

Run a single spec file with `busted spec/loadout_spec.lua` while Lua 5.1 is
active. `just build` requires a Git checkout and a working `wowpack` installation;
it is not needed for tests or normal development.

## License

Released under the MIT License — see [LICENSE](./LICENSE).
