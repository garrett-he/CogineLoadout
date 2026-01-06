# CogineLoadout API Reference

CogineLoadout provides named, filterable loadout bundles for the
[Cogine](https://github.com/garrett-he/Cogine) command and automation framework.

CogineLoadout itself declares `## Dependencies: Cogine` in
[CogineLoadout.toc](../CogineLoadout.toc). An extension add-on that calls
CogineLoadout APIs must declare both dependencies so loading order is correct:

```text
## Dependencies: Cogine, CogineLoadout
```

All exported functions are flat globals named `CogineLoadout_*`; internal helpers
start with `_CogineLoadout_`. There is no `CogineLoadout` table namespace.

## Runtime conventions

- **Lua 5.1**: runs inside the World of Warcraft Lua VM.
- **Errors vs. warnings**: invalid API arguments, unknown loadouts, duplicate
  definitions, invalid containers and failing filters raise `COGINE_ERROR` via
  `Cogine_RaiseEvent("COGINE_ERROR", ...)` and return `false` instead of throwing
  a Lua error. Missing or malformed `name` arguments to the `loadout enable`
  slash command print a `Cogine_PrintWarning` and never overwrite
  `Cogine_GetLastError()`.
- **Dynamic globals**: module code reads `CogineLoadoutDB` and `Cogine_*`
  functions dynamically at call time.
- **Lua truthiness**: returning `nil` from an event handler is not a veto; Cogine
  event bus vetoes only happen when a handler returns strict boolean `false`.

## SavedVariables and lifecycle

`CogineLoadout.toc` declares:

```text
## SavedVariablesPerCharacter: CogineLoadoutDB
```

`CogineLoadoutDB` is initialized to `{}` by `lib/loadout.lua` when nil. It only
stores boolean `true` values keyed by loadout name (`CogineLoadoutDB[name] = true`)
or `nil` when cleared, so it always serializes safely. Manual enables recorded by
`CogineLoadout_Enable` or `loadout enable` are retried on every initial login and
UI reload (`/reload`) alongside loadouts with `autoEnable = true`.

On `PLAYER_ENTERING_WORLD` with `isInitialLogin` or `isReloadingUi` set, the login
frame unregisters itself and attempts each matching loadout under `pcall`. A failed
or non-enabled loadout prints `Loadout '<name>' was not enabled.` via
`Cogine_PrintWarning` without blocking other loadouts. The event is unregistered
after the first handled login or reload, so it never runs twice in one session.

## Loadout specification

`CogineLoadout_DefineLoadout(name, loadout)` accepts these optional fields:

| Field        | Type   | Description                                      |
| ------------ | ------ | ------------------------------------------------ |
| `filters`    | table  | Map of filter name to array of filter arguments. |
| `preload`    | table  | Array of loadout names loaded first.             |
| `commands`   | table  | Array of Cogine command strings run in order.    |
| `autoEnable` | any    | Truthy values auto-load on login or UI reload.   |
| `__enabled`  | boolean| Internal runtime flag managed by CogineLoadout.  |

`filters`, `preload` and `commands`, when non-nil, must all be tables or the
definition is rejected with `COGINE_ERROR`. `__enabled` starts as `false` on the
internal copy; do not write it yourself.

## Public functions

### `CogineLoadout_DefineLoadout(name, loadout) -> boolean`

Registers a loadout named by a non-empty string `name`.

- Returns `false` with `COGINE_ERROR` if `name` is not a non-empty string, if
  `loadout` is not a table, if `name` is already defined, or if any non-nil
  `filters`/`preload`/`commands` field is not a table. On duplicate names the
  original definition is kept unchanged.
- Stores an internal shallow copy of `loadout` and also shallow-copies the
  `preload` and `commands` arrays. The caller's table is never given `__enabled`.
  Mutating the original `preload` or `commands` array afterwards does not affect
  the registered loadout (mutating nested `filters` sub-tables is not isolated).
- Returns `true` on success.

### `CogineLoadout_UndefineLoadout(name) -> boolean`

Removes a defined loadout, clears `CogineLoadoutDB[name]` and clears any leftover
loading marker. Returns `false` with `COGINE_ERROR` if `name` is not a non-empty
string or is not defined.

Does **not** undo commands that already ran or `on=` queues already registered
(see "No unload semantics" below).

### `CogineLoadout_GetAllDefinedLoadouts() -> table`

Returns a shallow `name -> record` map copy. Adding, removing or replacing keys
on the returned map does not change the registry. The record values are the live
internal records (treat them as read-only).

### `CogineLoadout_Load(name, force) -> boolean`

Loads a loadout if not already enabled. Returns `true` on success and `false` on
failure without throwing on user input.

1. Validates `name` is a non-empty string and defined (`COGINE_ERROR` otherwise).
2. If `loadout.__enabled` is already `true`, returns `true` immediately without
   re-running filters, preloads or commands.
3. Checks `loadingLoadouts[name]` **before** firing events; a preload cycle raises
   `COGINE_ERROR` (`Circular preload detected...`) and returns `false`.
4. When `force` is not truthy, raises `COGINELOADOUT_LOADOUT_LOAD` under `pcall`
   with `(loadout, name)`. Strict `false` from the event leaves `__enabled` false
   and returns `false` (ordinary filter vetoes do not raise an extra error).
   If an external listener throws, `pcall` catches it and `Load` raises
   `COGINE_ERROR` and returns `false`. `force = true` skips this gate event
   entirely, but never skips cycle detection or undefined-name checks.
5. Sets the loading marker and recursively loads each `preload` name with the
   same `force` flag. If any preload fails, clears the marker and returns `false`
   for the parent: the parent runs no commands and is not marked enabled.
   **Loading is not transactional**: sibling preloads that already finished keep
   their `__enabled = true` state and their executed commands are not rolled back.
   In a pure cycle chain every node is still waiting on its prerequisite, so no
   node in that chain becomes enabled.
6. Runs every `commands` entry through `Cogine_ExecuteString(str)` in `ipairs`
   order, counting calls that return `false` (unknown command, parse error,
   failing handler, or `if=` veto) and continuing with the rest. Then clears the
   loading marker, sets `__enabled = true`, prints one summary warning via
   `Cogine_PrintWarning` when `failures > 0` using format string
   `"%d command(s) in loadout '%s' failed or were skipped."`, and prints
   `Loadout '<name>' enabled.` via `Cogine_PrintInfo`.

Commands containing `on=` only enqueue onto Cogine's game-event queue during this
stage. A successful enqueue makes `Cogine_ExecuteString` return `true`, so the
loadout load stage completes and `__enabled` becomes `true`; results when the game
event later fires never revoke `__enabled`.

### `CogineLoadout_Enable(name) -> boolean`

Marks a loadout as manually enabled and loads it now. Returns `false` with
`COGINE_ERROR` (without touching the SavedVariables table) if `name` is invalid
or undefined. Otherwise writes `CogineLoadoutDB[name] = true` first and returns
`CogineLoadout_Load(name)`. If current filters reject the loadout, the function
returns `false` but the `CogineLoadoutDB` flag is retained so login retries it.

### `CogineLoadout_RegisterFilter(name, handler) -> boolean`

Registers a custom filter function. `name` must be a non-empty string and
`handler` a function; invalid arguments or duplicate filter names raise
`COGINE_ERROR` and return `false`. Returns `true` on success.

The handler is called as `handler(args)` where `args` is the array passed for that
filter in `loadout.filters` (or `{}` if nil). Return truthy to pass, falsy to
reject. Handler errors are caught with `pcall` by the checker.

## Internal filter checker

`_CogineLoadout_CheckFilters(filters) -> boolean` is used by `etc/events.lua`:

- `nil` returns `true`; a non-table raises `COGINE_ERROR` and returns `false`.
- Iterates with `pairs` (order is unspecified; do not rely on execution order).
- Unregistered filters and non-table non-nil argument values each raise
  `COGINE_ERROR` and set the result to `false`.
- Once the result is `false`, remaining filter handler functions are not called
  (though unknown filter names are still reported).
- Calls `handler(args or {})` under `pcall`. Exceptions raise `COGINE_ERROR` and
  set `false`; results are normalized to strict `true` or `false`.

## Events

### `COGINELOADOUT_LOADOUT_LOAD(loadout, name)`

Raised on Cogine's internal event bus before a non-forced load runs. Listeners
receive the internal `loadout` record table and its string `name`.
`etc/events.lua` registers a built-in listener that checks `loadout.filters`
through the internal filter checker for table values and returns `false` for
non-table `loadout` values.

Any listener returning strict `false` stops Cogine event dispatch and vetoes the
load. Returning `nil` or `true` does **not** veto. Remove custom listeners with
`Cogine_UnregisterEvent("COGINELOADOUT_LOADOUT_LOAD", handler)`.

## Built-in filters (`etc/filters.lua`)

All filters expect an array table and match with `tContains`, returning strict
booleans. Missing WoW API functions or `nil` results return `false` safely.

| Filter       | Argument array | Matches                                        |
| ------------ | -------------- | ---------------------------------------------- |
| `classes`    | strings        | Localized class name or uppercase English token. |
| `characters` | strings        | `First` or `First Last` (see notes below).     |
| `instances`  | strings        | Instance type (`"party"`, `"raid"`, etc.).     |
| `races`      | strings        | Localized race name.                           |
| `realms`     | strings        | Realm name.                                    |
| `talents`    | strings        | Specialization name.                           |
| `expansions` | numbers        | `GetExpansionLevel()` number (for example `11`). |

Notes:

- `classes`: `{ "Warrior" }` and `{ "WARRIOR" }` both match a warrior, and localized
  class names such as `{ "战士" }` also match.
- `characters`: `UnitName("player")` second return is often the realm and may be
  `""` on the home realm. When the second return is a non-empty string, the full
  name is `"First Last"`; otherwise it is just `"First"` (never `"First "`).
  Empty or nil `firstName` returns `false`.
- `talents`: checks both `GetSpecialization` and `GetSpecializationInfo` exist and
  `GetSpecialization()` returns a non-nil index, so clients without specialization
  APIs or characters with no chosen specialization safely return `false`.

## Slash commands

All commands run through Cogine's `/cogine` slash entry (empty `/cogine` runs
`help`). Cogine's `help` command also lists all `loadout*` commands automatically.

| Command                              | Description                              |
| ------------------------------------ | ---------------------------------------- |
| `/cogine loadout`                    | Print sorted `loadout ` subcommands.     |
| `/cogine loadout list`               | List sorted loadouts with color status.  |
| `/cogine loadout enable name=<name>` | Persist manual enable and load `<name>`. |
| `/cogine help`                       | List all registered Cogine commands.     |

`loadout list` prints `<name>: |cff00ff00Enabled|r` or
`<name>: |cffff0000Disabled|r`. `loadout` prints `"CogineLoadout subcommands:"`
followed by sorted `name: help` lines.

`loadout enable` argument handling:

- Missing `args.name` (or non-table `args`): prints warning
  `Missing required argument 'name'.`
- Non-string `name` (for example bare `123` or `true`) or `""`: prints warning
  `Argument 'name' must be a non-empty string.`
- Both warnings return normally from the handler, do not raise `COGINE_ERROR` and
  do not change `Cogine_GetLastError()`.

## Cogine command syntax and execution notes

`loadout.commands` strings are parsed by Cogine, not by CogineLoadout:

- Each argument is `key=value`. Bare values convert `"true"`, `"false"`, `"nil"`,
  integers and decimals to their Lua types; other bare values stay strings.
- Quote values containing spaces or quotes with matching single or double quotes:
  quoted values always stay strings (including `""` for empty string).
- Malformed tokens (stray text, missing value, unclosed quote, trailing text after
  a closing quote) reject the **whole** command, raise `COGINE_ERROR` and make
  `Cogine_ExecuteString` return `false`. Wrap expressions with spaces/quotes:
  `mark id=1 if='UnitName("player") == "Tester"'`.
- `if=` is evaluated by Cogine's `COGINE_COMMAND_EXECUTE` listener before the
  handler. A `false`/`nil` result or evaluation error skips the command and makes
  `Cogine_ExecuteString` return `false`. That counts as one failed/skipped command
  in a loadout (contributing to the summary warning), **not** a loadout gate veto:
  other commands in the loadout still run and the loadout becomes enabled.
- `on=<GAME_EVENT>` removes `on` from `args`, registers a trigger on Cogine's
  listener frame and enqueues the command for the whole session until `/reload`.
  Every time that game event fires, the handler runs as `handler(args, event, ...)`.
- Do not call `loadstring`/`load` or expect Lua code strings inside `commands`;
  use registered Cogine command names with `key=value` arguments.

## No unload semantics

CogineLoadout has no disable/unload API. Executing Cogine commands and enqueuing
`on=` triggers can have side effects that cannot be reversed generically.
`UndefineLoadout` only removes the registry entry and SavedVariables flag; it does
not reverse previously executed commands or clear queued `on=` entries.
