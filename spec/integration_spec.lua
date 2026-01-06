local helper = dofile("spec/helper.lua")

describe("CogineLoadout integration", function()
    local savedGlobals
    local env

    local function shallowCopy(source)
        local copy = {}
        if source then
            for key, value in pairs(source) do
                copy[key] = value
            end
        end
        return copy
    end

    local function buildEnv(opts)
        opts = opts or {}
        local current = {
            frames = {},
            lines = {}
        }

        _G["SlashCmdList"] = {}
        _G["SLASH_COGINE1"] = nil
        _G["CogineConfig"] = shallowCopy(opts.initialConfig)
        _G["CogineLoadoutDB"] = shallowCopy(opts.initialDB)

        _G.print = function(text)
            current.lines[#current.lines + 1] = tostring(text)
        end
        _G.CreateFrame = function()
            local frame = helper.newMockFrame()
            current.frames[#current.frames + 1] = frame
            return frame
        end
        _G.GetAddOnMetadata = function(addon, field)
            if field == "Version" then
                if addon == "Cogine" then
                    return "cogine-test-version"
                elseif addon == "CogineLoadout" then
                    return "loadout-test-version"
                end
            end
            return nil
        end
        _G.UnitClass = function()
            return "Warrior", "WARRIOR"
        end
        _G.UnitName = function()
            return "Tester", ""
        end
        _G.UnitRace = function()
            return "Human"
        end
        _G.IsInInstance = function()
            return false, "none"
        end
        _G.GetRealmName = function()
            return "TestRealm"
        end
        _G.GetSpecialization = function()
            return 2
        end
        _G.GetSpecializationInfo = function(index)
            if index == 2 then
                return 71, "Fury"
            end
            return nil
        end
        _G.GetExpansionLevel = function()
            return 11
        end
        _G.tContains = function(list, value)
            for _, item in ipairs(list) do
                if item == value then
                    return true
                end
            end
            return false
        end

        helper.loadAddonFromToc(helper.cogineRoot() .. "/Cogine.toc")
        helper.loadAddonFromToc("CogineLoadout.toc")

        return current
    end

    local function fireOnFrames(current, eventName, ...)
        local snapshot = {}
        for index = 1, #current.frames do
            snapshot[index] = current.frames[index]
        end
        for _, frame in ipairs(snapshot) do
            if frame.events[eventName] and frame.scripts["OnEvent"] then
                frame.scripts["OnEvent"](frame, eventName, ...)
            end
        end
    end

    local function fireLogin(current, isInitialLogin, isReloadingUi)
        fireOnFrames(current, "PLAYER_ENTERING_WORLD", isInitialLogin, isReloadingUi)
    end

    local function outputText(current)
        return table.concat(current.lines, "\n")
    end

    local function clearOutput(current)
        current.lines = {}
    end

    local function countLoginListeners(current)
        local count = 0
        for _, frame in ipairs(current.frames) do
            if frame.events["PLAYER_ENTERING_WORLD"] then
                count = count + 1
            end
        end
        return count
    end

    before_each(function()
        savedGlobals = {}
        for key, value in pairs(_G) do
            savedGlobals[key] = value
        end

        env = buildEnv()
    end)

    after_each(function()
        local toRemove = {}
        for key in pairs(_G) do
            if savedGlobals[key] == nil then
                toRemove[#toRemove + 1] = key
            end
        end
        for _, key in ipairs(toRemove) do
            _G[key] = nil
        end
        for key, value in pairs(savedGlobals) do
            _G[key] = value
        end
    end)

    it("should expose public API globals and run slash subcommands via SlashCmdList", function()
        assert.equals("/cogine", _G["SLASH_COGINE1"])
        assert.is_function(SlashCmdList["COGINE"])
        assert.is_function(CogineLoadout_DefineLoadout)
        assert.is_function(CogineLoadout_UndefineLoadout)
        assert.is_function(CogineLoadout_GetAllDefinedLoadouts)
        assert.is_function(CogineLoadout_Load)
        assert.is_function(CogineLoadout_Enable)
        assert.is_function(CogineLoadout_RegisterFilter)
        assert.is_table(CogineLoadoutDB)

        assert.is_true(CogineLoadout_DefineLoadout("test", {}))

        SlashCmdList["COGINE"]("loadout")
        local text = outputText(env)
        assert.is_truthy(string.find(text, "CogineLoadout subcommands:", 1, true))
        assert.is_truthy(string.find(text, "loadout enable: Load the specified loadout", 1, true))

        clearOutput(env)
        SlashCmdList["COGINE"]("loadout list")
        assert.is_truthy(string.find(outputText(env), "test: |cffff0000Disabled|r", 1, true))

        SlashCmdList["COGINE"]("loadout enable name=test")
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["test"].__enabled)
        assert.is_true(CogineLoadoutDB["test"])

        clearOutput(env)
        SlashCmdList["COGINE"]("loadout list")
        assert.is_truthy(string.find(outputText(env), "test: |cff00ff00Enabled|r", 1, true))

        clearOutput(env)
        SlashCmdList["COGINE"]("help")
        assert.is_truthy(string.find(outputText(env), "cogine-test-version", 1, true))
        assert.is_truthy(string.find(outputText(env), "loadout enable", 1, true))
    end)

    it("should run real Cogine commands with types, quotes, if=, and on=", function()
        local records = {}
        Cogine_RegisterCommand("record", "Capture arguments", function(args, event)
            records[#records + 1] = {
                kind = args.kind,
                num = args.num,
                flag = args.flag,
                label = args.label,
                event = event
            }
        end)

        assert.is_true(CogineLoadout_DefineLoadout("complex", {
            commands = {
                "record kind=bare num=42 flag=true label=simple",
                'record kind="hello world" label="two words"',
                'record kind=whenTrue if=\'UnitName("player") == "Tester"\'',
                'record kind=whenFalse if=\'UnitName("player") == "Other"\'',
                "record kind=deferred on=MOCK_COMBAT_EVENT"
            }
        }))

        SlashCmdList["COGINE"]("loadout enable name=complex")
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["complex"].__enabled)
        assert.equals(3, #records)

        assert.equals("bare", records[1].kind)
        assert.equals(42, records[1].num)
        assert.equals(true, records[1].flag)
        assert.equals("simple", records[1].label)
        assert.equals("hello world", records[2].kind)
        assert.equals("two words", records[2].label)
        assert.equals("whenTrue", records[3].kind)
        assert.is_truthy(string.find(
            outputText(env),
            "1 command(s) in loadout 'complex' failed or were skipped.",
            1,
            true
        ))

        fireOnFrames(env, "MOCK_COMBAT_EVENT")
        assert.equals(4, #records)
        assert.equals("deferred", records[4].kind)
        assert.equals("MOCK_COMBAT_EVENT", records[4].event)
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["complex"].__enabled)
    end)

    it("should reject filtered slash enables and warn for failed auto-loads on login", function()
        local runs = 0
        Cogine_RegisterCommand("markrun", "Count runs", function()
            runs = runs + 1
        end)

        assert.is_true(CogineLoadout_DefineLoadout("raidonly", {
            filters = { instances = { "raid" } },
            commands = { "markrun" }
        }))
        assert.is_true(CogineLoadout_DefineLoadout("autoFail", {
            autoEnable = true,
            filters = { instances = { "raid" } }
        }))
        assert.is_true(CogineLoadout_DefineLoadout("autoOk", {
            autoEnable = true,
            commands = { "markrun" }
        }))

        SlashCmdList["COGINE"]("loadout enable name=raidonly")
        assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["raidonly"].__enabled)
        assert.is_true(CogineLoadoutDB["raidonly"])

        fireLogin(env, true, false)
        assert.equals(1, runs)
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["autoOk"].__enabled)
        assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["raidonly"].__enabled)

        local text = outputText(env)
        assert.is_truthy(string.find(text, "Loadout 'autoFail' was not enabled.", 1, true))
        assert.is_truthy(string.find(text, "Loadout 'raidonly' was not enabled.", 1, true))
    end)

    it("should handle initial login once, unregister, and isolate auto-load exceptions", function()
        local runs = {}
        Cogine_RegisterCommand("track", "Track runs", function(args)
            runs[args.group] = (runs[args.group] or 0) + 1
        end)

        assert.is_true(CogineLoadout_DefineLoadout("auto", {
            autoEnable = true,
            commands = { "track group=auto" }
        }))
        assert.is_true(CogineLoadout_DefineLoadout("persisted", {
            commands = { "track group=persisted" }
        }))
        assert.is_true(CogineLoadout_DefineLoadout("manualOnly", {
            commands = { "track group=manual" }
        }))
        CogineLoadoutDB["persisted"] = true

        assert.is_true(CogineLoadout_DefineLoadout("broken", { autoEnable = true }))
        local originalLoad = CogineLoadout_Load
        _G.CogineLoadout_Load = function(name, force)
            if name == "broken" then
                error("simulated unexpected loader crash")
            end
            return originalLoad(name, force)
        end

        fireLogin(env, false, false)
        assert.is_nil(runs.auto)

        assert.equals(2, countLoginListeners(env))
        fireLogin(env, true, false)
        assert.equals(0, countLoginListeners(env))
        assert.equals(1, runs.auto)
        assert.equals(1, runs.persisted)
        assert.is_nil(runs.manual)
        assert.is_truthy(string.find(outputText(env), "Loadout 'broken' was not enabled.", 1, true))

        _G.CogineLoadout_Load = originalLoad
        clearOutput(env)
        fireLogin(env, true, true)
        assert.equals(1, runs.auto)
        assert.equals(1, runs.persisted)
        assert.equals("", outputText(env))
    end)

    it("should auto-load on UI reload (isReloadingUi) as well as initial login", function()
        local count = 0
        Cogine_RegisterCommand("reloadcount", "Count reload loads", function()
            count = count + 1
        end)
        assert.is_true(CogineLoadout_DefineLoadout("onreload", {
            autoEnable = true,
            commands = { "reloadcount" }
        }))

        fireLogin(env, false, true)
        assert.equals(1, count)
        assert.equals(0, countLoginListeners(env))
        fireLogin(env, true, false)
        assert.equals(1, count)
    end)

    it("should simulate /reload by reloading both TOCs in a fresh environment with SavedVariables", function()
        Cogine_RegisterCommand("markfirst", "First session marker", function() end)
        assert.is_true(CogineLoadout_DefineLoadout("persistent", { commands = { "markfirst" } }))
        assert.is_true(CogineLoadout_DefineLoadout("notSaved", {}))

        SlashCmdList["COGINE"]("loadout enable name=persistent")
        SlashCmdList["COGINE"]("config set key=logLevel value=4")
        assert.is_true(CogineLoadoutDB["persistent"])
        assert.equals(4, _G.CogineConfig["logLevel"])

        local savedDB = shallowCopy(CogineLoadoutDB)
        local savedConfig = shallowCopy(_G.CogineConfig)
        local oldSlashHandler = SlashCmdList["COGINE"]

        env = buildEnv({ initialDB = savedDB, initialConfig = savedConfig })
        assert.is_nil(Cogine_GetLastError(), "fresh TOC reload must not cause duplicate command registration")
        assert.is_not_true(SlashCmdList["COGINE"] == oldSlashHandler)
        assert.equals("/cogine", _G["SLASH_COGINE1"])
        assert.is_true(CogineLoadoutDB["persistent"])
        assert.is_nil(CogineLoadoutDB["notSaved"])

        local secondRuns = 0
        Cogine_RegisterCommand("marksecond", "Second session marker", function()
            secondRuns = secondRuns + 1
        end)
        assert.is_true(CogineLoadout_DefineLoadout("persistent", { commands = { "marksecond" } }))
        assert.is_true(CogineLoadout_DefineLoadout("notSaved", {}))

        SlashCmdList["COGINE"]("loadout list")
        assert.is_truthy(string.find(outputText(env), "persistent: |cffff0000Disabled|r", 1, true))

        fireLogin(env, false, true)
        assert.equals(1, secondRuns)
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["persistent"].__enabled)
        assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["notSaved"].__enabled)
        assert.equals(4, _G.CogineConfig["logLevel"])
    end)

    it("should allow external listeners to veto public loads until unregistered", function()
        assert.is_true(CogineLoadout_DefineLoadout("guarded", {}))
        local listener = function(_, name)
            return name ~= "guarded"
        end

        Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", listener)
        assert.is_false(CogineLoadout_Load("guarded"))
        assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["guarded"].__enabled)

        Cogine_UnregisterEvent("COGINELOADOUT_LOADOUT_LOAD", listener)
        assert.is_true(CogineLoadout_Load("guarded"))
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["guarded"].__enabled)
    end)
end)
