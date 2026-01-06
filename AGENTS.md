# AGENTS.md

Agent guidelines for CogineLoadout, a World of Warcraft loadout management
add-on built on Cogine. See `docs/API.md` and `README.md` for full references.

## Runtime and design constraints

- Target **Lua 5.1** exactly: never use `goto`, `//`, bitwise operators, `_ENV`,
  native `table.pack` or `table.unpack`.
- Never use `loadstring` or `load`; loadout commands are Cogine command strings
  and `if=` conditions are evaluated by Cogine's AST interpreter.
- Expose flat globals only: public `CogineLoadout_*`, internal `_CogineLoadout_*`,
  and `CogineLoadoutDB`. Never create a `CogineLoadout` table namespace or add
  compatibility shims for older framework prefixes.
- Keep `## Interface` values in `CogineLoadout.toc` unchanged unless the user
  explicitly asks to change them. Declare `## Dependencies: Cogine`.

## Build, lint and test commands

Always run Lua tools under **Lua 5.1**. With `luaver`, switch Lua and LuaRocks
first so `luacheck` and `busted` use 5.1:

```sh
luaver use 5.1.5
luaver use-luarocks 3.11.1
just check
```

- `just check` — lint plus tests (0 warnings, 0 failures).
- `just lint` / `just test` — `luacheck lib etc main.lua spec` or `busted`.
- Single file: `busted spec/<file>_spec.lua` (with Lua 5.1 active).
- `just build` — packages with `wowpack` (optional).

Cogine test lookup: `COGINE_ROOT` env var, `../Cogine`, `Cogine/` (CI layout).

## Layout and load order

```text
CogineLoadout.toc   Manifest: Dependencies Cogine, SavedVariablesPerCharacter
lib/loadout.lua     Registry, filters, preload cycle checks, loader (first Lua)
etc/events.lua      COGINELOADOUT_LOADOUT_LOAD gate wiring
etc/commands.lua    loadout, loadout list, loadout enable Cogine commands
etc/filters.lua     Seven built-in filters
main.lua            Login/UI reload auto-enable frame (last in TOC)
spec/               Busted specs and shared spec/helper.lua
docs/API.md         Public API reference for extension authors
```

- Use **backslash paths** in `.toc` (for example `lib\loadout.lua`) and keep
  `main.lua` last plus a trailing newline (`toc_spec` checks `"\nmain.lua\n"`).
- `spec/toc_spec.lua` checks that every file using `_?CogineLoadout_%w+` or
  `CogineLoadoutDB` comes after its defining file in the TOC. It skips only
  whole-line comments, so avoid cross-file global names in strings or comments.
- Define globals at line start (`Name = function(...)` or `function Name(...)`).
  Define `CogineLoadout_*` globals in `lib/loadout.lua` and place new files in
  the TOC before their callers.
- Declare writable globals in `.luacheckrc` `globals` and WoW/Cogine/Busted
  names in `read_globals` (`std = "lua51"`).

## Error, warning and behavior invariants

- Never throw Lua errors on bad user input (bad loadout/filter names, non-table
  specs or container fields, undefined loadouts, duplicate registrations).
  Report via `Cogine_RaiseEvent("COGINE_ERROR", ...)` and return `false`.
- Use `Cogine_PrintWarning` for missing/malformed `name` on `loadout enable`;
  those warnings must not raise `COGINE_ERROR` or change `Cogine_GetLastError()`.
- Wrap filter handlers in `pcall` and call `Cogine_RaiseEvent` for the load gate
  inside `pcall` so faulty external listeners cannot break login loops.
- `Cogine_RaiseEvent` vetoes only on strict `false` (`nil` does not veto) and
  returns `true` when no listeners exist. Filter rejection tests must load
  `etc/events.lua` or they silently bypass the filter gate.
- Access `CogineLoadoutDB` and `Cogine_*` globals dynamically at call time; do not
  cache them into file-local aliases (stubs and SavedVariables replacement rely
  on dynamic lookup).
- Preload failures abort the current loadout without enabling it, but completed
  sibling preloads are not rolled back. `force = true` skips only the gate event,
  never cycle or undefined-name checks. `on=` success means enqueued.
- No disable/unload feature: executed commands and `on=` queues are not undone.

## Testing and documentation sync

- Specs load module files fresh per test (`before_each`) and restore all modified
  globals (`print`, `CreateFrame`, `SlashCmdList`, `SLASH_COGINE1`, WoW unit APIs)
  in `after_each`. Tests must not print unsolicited output.
- Simulate `/reload` in tests by building a brand-new WoW mock environment and
  reloading both `Cogine.toc` and `CogineLoadout.toc`, carrying only SavedVariables
  tables across. Re-running only this add-on's Lua files on a live Cogine registry
  causes duplicate command registration errors.
- When public APIs, fields, filters, commands or load order change, update
  `CogineLoadout.toc` (new files), `.luacheckrc`, `docs/API.md`, both
  `README.md` and `README_zhCN.md`, and the specs in the same change.
- Keep Markdown lines <= 88 columns (badge URL lines excepted).

## Formatting and commits

- Write code, comments, tests and docs in **English** (`README_zhCN.md` in
  Simplified Chinese). Commit messages in English Conventional Commits.
- Indent 4 spaces (2 in YAML and `.pkgmeta`), LF endings, final newline, no
  trailing whitespace. Lua max line length 120 (`luacheck`), Markdown 88.
