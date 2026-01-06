local helper = dofile("spec/helper.lua")

describe("loadout core", function()
    local savedGlobals
    local warnings
    local infos
    local frames

    local function loadCore()
        assert(loadfile("lib/loadout.lua"))()
    end

    local function loadGate()
        assert(loadfile("etc/events.lua"))()
    end

    before_each(function()
        savedGlobals = {}
        for key, value in pairs(_G) do
            savedGlobals[key] = value
        end

        warnings = {}
        infos = {}
        frames = {}

        _G.print = function() end
        _G.CogineLoadoutDB = nil
        _G.CreateFrame = function()
            local frame = helper.newMockFrame()
            frames[#frames + 1] = frame
            return frame
        end
        _G.tContains = function(list, value)
            for _, item in ipairs(list) do
                if item == value then
                    return true
                end
            end
            return false
        end

        helper.loadCogineLibs()
        loadCore()

        _G.Cogine_PrintWarning = function(text, ...)
            warnings[#warnings + 1] = select("#", ...) > 0 and string.format(text, ...) or tostring(text)
        end
        _G.Cogine_PrintInfo = function(text, ...)
            infos[#infos + 1] = select("#", ...) > 0 and string.format(text, ...) or tostring(text)
        end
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

    describe("definition and CRUD", function()
        it("should define, list, and undefine loadouts with strict booleans", function()
            assert.is_true(CogineLoadout_DefineLoadout("one", { autoEnable = true }))
            local all = CogineLoadout_GetAllDefinedLoadouts()
            assert.is_table(all["one"])
            assert.is_false(all["one"].__enabled)
            assert.is_true(all["one"].autoEnable)

            CogineLoadoutDB["one"] = true
            assert.is_true(CogineLoadout_UndefineLoadout("one"))
            assert.is_nil(CogineLoadout_GetAllDefinedLoadouts()["one"])
            assert.is_nil(CogineLoadoutDB["one"])
        end)

        it("should reject invalid names and non-table loadout specs", function()
            local invalidNames = { false, "", 123, true }
            for _, badName in ipairs(invalidNames) do
                assert.has_no.errors(function()
                    assert.is_false(CogineLoadout_DefineLoadout(badName, {}))
                    assert.is_false(CogineLoadout_Load(badName))
                    assert.is_false(CogineLoadout_Enable(badName))
                    assert.is_false(CogineLoadout_UndefineLoadout(badName))
                end)
            end
            assert.has_no.errors(function()
                assert.is_false(CogineLoadout_Load(nil))
                assert.is_false(CogineLoadout_DefineLoadout(nil, {}))
            end)
            assert.is_false(CogineLoadout_DefineLoadout("t", nil))
            assert.is_false(CogineLoadout_DefineLoadout("t", "bad"))
            assert.is_truthy(string.find(Cogine_GetLastError(), "table", 1, true))
            assert.is_table(CogineLoadoutDB)
            assert.is_nil(next(CogineLoadoutDB))
        end)

        it("should reject non-table container fields without registering", function()
            assert.is_false(CogineLoadout_DefineLoadout("badfilters", { filters = "classes" }))
            assert.is_false(CogineLoadout_DefineLoadout("badpreload", { preload = "base" }))
            assert.is_false(CogineLoadout_DefineLoadout("badcommands", { commands = 42 }))
            assert.is_nil(next(CogineLoadout_GetAllDefinedLoadouts()))
        end)

        it("should keep the original definition on duplicate names", function()
            local executed = {}
            Cogine_RegisterCommand("mark", "Record", function(args)
                executed[#executed + 1] = args.value
            end)

            assert.is_true(CogineLoadout_DefineLoadout("dup", { commands = { "mark value=original" } }))
            assert.is_false(CogineLoadout_DefineLoadout("dup", { commands = { "mark value=duplicate" } }))
            assert.is_truthy(string.find(Cogine_GetLastError(), "already exists", 1, true))

            assert.is_true(CogineLoadout_Load("dup"))
            assert.same({ "original" }, executed)
        end)

        it("should reject loading or undefining unknown loadouts with COGINE_ERROR", function()
            Cogine_SetLastError("previous")
            assert.is_false(CogineLoadout_Load("missing"))
            assert.is_truthy(string.find(Cogine_GetLastError(), "not defined", 1, true))
            Cogine_SetLastError("previous")
            assert.is_false(CogineLoadout_UndefineLoadout("missing"))
            assert.is_truthy(string.find(Cogine_GetLastError(), "not defined", 1, true))
            assert.is_false(CogineLoadout_Enable("missing"))
            assert.is_nil(CogineLoadoutDB["missing"])
        end)

        it("should return a shallow map copy from GetAllDefinedLoadouts", function()
            assert.is_true(CogineLoadout_DefineLoadout("keep", {}))
            local first = CogineLoadout_GetAllDefinedLoadouts()
            local second = CogineLoadout_GetAllDefinedLoadouts()
            assert.is_false(first == second)
            assert.is_true(first["keep"] == second["keep"])

            first["injected"] = {}
            first["keep"] = nil
            local fresh = CogineLoadout_GetAllDefinedLoadouts()
            assert.is_not_nil(fresh["keep"])
            assert.is_nil(fresh["injected"])
        end)
    end)

    describe("input copying and command execution", function()
        it("should not mutate caller tables or alias preload/commands arrays", function()
            local input = {
                preload = { "base" },
                commands = { "mark value=fromarray" },
                autoEnable = true
            }
            assert.is_true(CogineLoadout_DefineLoadout("base", { commands = { "mark value=base" } }))
            assert.is_true(CogineLoadout_DefineLoadout("main", input))
            assert.is_nil(input.__enabled)

            input.preload[1] = "mutated"
            input.commands[1] = "mark value=mutated"

            local executed = {}
            Cogine_RegisterCommand("mark", "Record", function(args)
                executed[#executed + 1] = args.value
            end)
            assert.is_true(CogineLoadout_Load("main"))
            assert.same({ "base", "fromarray" }, executed)
        end)

        it("should run commands in order, continue past failures/skips, and warn once", function()
            local executed = {}
            Cogine_RegisterCommand("mark", "Record", function(args)
                executed[#executed + 1] = args.id
            end)
            Cogine_RegisterCommand("explode", "Fail on purpose", function()
                error("intentional failure")
            end)

            assert.is_true(CogineLoadout_DefineLoadout("batch", {
                commands = { "mark id=1", "explode", "mark id=2 if=false", "mark id=3" }
            }))
            assert.is_true(CogineLoadout_Load("batch"))

            assert.same({ 1, 3 }, executed)
            assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["batch"].__enabled)
            assert.same({ "2 command(s) in loadout 'batch' failed or were skipped." }, warnings)
            assert.same({ "Loadout 'batch' enabled." }, infos)

            assert.is_true(CogineLoadout_Load("batch"))
            assert.same({ 1, 3 }, executed)
            assert.equals(1, #warnings)
        end)

        it("should treat on= commands as enqueued and stay enabled after later execution", function()
            local executed = {}
            Cogine_RegisterCommand("mark", "Record", function(args, event)
                executed[#executed + 1] = tostring(args.id) .. ":" .. tostring(event or "immediate")
            end)

            assert.is_true(CogineLoadout_DefineLoadout("queued", {
                commands = { "mark id=deferred on=MOCK_LOAD_EVENT", "mark id=now" }
            }))
            assert.is_true(CogineLoadout_Load("queued"))
            assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["queued"].__enabled)
            assert.same({}, warnings)
            assert.same({ "now:immediate" }, executed)

            local triggerFrame
            for _, frame in ipairs(frames) do
                if frame.events["MOCK_LOAD_EVENT"] then
                    triggerFrame = frame
                    break
                end
            end
            assert.is_not_nil(triggerFrame)
            triggerFrame.scripts["OnEvent"](triggerFrame, "MOCK_LOAD_EVENT")
            assert.same({ "now:immediate", "deferred:MOCK_LOAD_EVENT" }, executed)
            assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["queued"].__enabled)
        end)
    end)

    describe("preload chains and cycles", function()
        it("should load preloads in order and share common preloads once", function()
            local order = {}
            Cogine_RegisterCommand("step", "Record step", function(args)
                order[#order + 1] = args.name
            end)

            assert.is_true(CogineLoadout_DefineLoadout("base", { commands = { "step name=base" } }))
            assert.is_true(CogineLoadout_DefineLoadout("left", { preload = { "base" }, commands = { "step name=L" } }))
            assert.is_true(CogineLoadout_DefineLoadout("right", { preload = { "base" }, commands = { "step name=R" } }))
            assert.is_true(CogineLoadout_DefineLoadout("top", {
                preload = { "left", "right" },
                commands = { "step name=T" }
            }))

            assert.is_true(CogineLoadout_Load("top"))
            assert.same({ "base", "L", "R", "T" }, order)
        end)

        it("should abort parent on missing preload and clear loading state", function()
            local executed = {}
            Cogine_RegisterCommand("step", "Record step", function(args)
                executed[#executed + 1] = args.name
            end)
            assert.is_true(CogineLoadout_DefineLoadout("parent", {
                preload = { "missing" },
                commands = { "step name=parent" }
            }))

            assert.is_false(CogineLoadout_Load("parent"))
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["parent"].__enabled)
            assert.same({}, executed)

            assert.is_true(CogineLoadout_UndefineLoadout("parent"))
            assert.is_true(CogineLoadout_DefineLoadout("parent", { commands = { "step name=reborn" } }))
            assert.is_true(CogineLoadout_Load("parent"))
            assert.same({ "reborn" }, executed)
        end)

        it("should break mutual cycles without enabling chain nodes and clean markers", function()
            local executed = {}
            Cogine_RegisterCommand("step", "Record step", function(args)
                executed[#executed + 1] = args.name
            end)
            assert.is_true(CogineLoadout_DefineLoadout("A", { preload = { "B" }, commands = { "step name=A" } }))
            assert.is_true(CogineLoadout_DefineLoadout("B", { preload = { "A" }, commands = { "step name=B" } }))

            assert.is_false(CogineLoadout_Load("A"))
            assert.is_truthy(string.find(Cogine_GetLastError(), "Circular preload", 1, true))
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["A"].__enabled)
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["B"].__enabled)
            assert.same({}, executed)

            assert.is_true(CogineLoadout_UndefineLoadout("A"))
            assert.is_true(CogineLoadout_DefineLoadout("A", { commands = { "step name=A2" } }))
            assert.is_true(CogineLoadout_Load("A"))
            assert.same({ "A2" }, executed)
        end)

        it("should reject self-cycles without enabling or leaving loading markers", function()
            local executed = {}
            Cogine_RegisterCommand("step", "Record step", function(args)
                executed[#executed + 1] = args.name
            end)
            assert.is_true(CogineLoadout_DefineLoadout("self", {
                preload = { "self" },
                commands = { "step name=self" }
            }))
            assert.is_false(CogineLoadout_Load("self"))
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["self"].__enabled)
            assert.same({}, executed)

            assert.is_true(CogineLoadout_UndefineLoadout("self"))
            assert.is_true(CogineLoadout_DefineLoadout("self", { commands = { "step name=ok" } }))
            assert.is_true(CogineLoadout_Load("self"))
            assert.same({ "ok" }, executed)
        end)

        it("should keep completed sibling preloads enabled while aborting the parent", function()
            local executed = {}
            Cogine_RegisterCommand("step", "Record step", function(args)
                executed[#executed + 1] = args.name
            end)
            assert.is_true(CogineLoadout_DefineLoadout("ok", { commands = { "step name=ok" } }))
            assert.is_true(CogineLoadout_DefineLoadout("parent", {
                preload = { "ok", "missing" },
                commands = { "step name=parent" }
            }))

            assert.is_false(CogineLoadout_Load("parent"))
            assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["ok"].__enabled)
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["parent"].__enabled)
            assert.same({ "ok" }, executed)
        end)
    end)

    describe("gating, force, and persistence", function()
        it("should enforce filters only when etc/events.lua gate is loaded", function()
            assert.is_true(CogineLoadout_RegisterFilter("never", function()
                return false
            end))

            assert.is_true(CogineLoadout_DefineLoadout("open", { filters = { never = {} } }))
            assert.is_true(CogineLoadout_Load("open"), "without etc/events.lua there is no gate listener")
            assert.is_true(CogineLoadout_UndefineLoadout("open"))

            loadGate()
            assert.is_true(CogineLoadout_DefineLoadout("closed", { filters = { never = {} } }))
            assert.is_false(CogineLoadout_Load("closed"))
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["closed"].__enabled)

            assert.is_true(CogineLoadout_Load("closed", true), "force bypasses filter gate")
            assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["closed"].__enabled)
        end)

        it("should persist manual enables before load and retain DB on filter veto", function()
            loadGate()
            assert.is_true(CogineLoadout_RegisterFilter("never", function()
                return false
            end))
            assert.is_true(CogineLoadout_DefineLoadout("manual", { filters = { never = {} } }))

            assert.is_false(CogineLoadout_Enable("manual"))
            assert.is_true(CogineLoadoutDB["manual"])
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["manual"].__enabled)

            assert.is_true(CogineLoadout_UndefineLoadout("manual"))
            assert.is_nil(CogineLoadoutDB["manual"])
        end)

        it("should force bypass external vetoes but never cycles or undefined names", function()
            local vetoCalls = 0
            Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", function()
                vetoCalls = vetoCalls + 1
                return false
            end)
            assert.is_true(CogineLoadout_DefineLoadout("guarded", {}))
            assert.is_false(CogineLoadout_Load("guarded"))
            assert.equals(1, vetoCalls)
            assert.is_true(CogineLoadout_Load("guarded", true))
            assert.equals(1, vetoCalls)

            assert.is_false(CogineLoadout_Load("nope", true))
            assert.is_true(CogineLoadout_DefineLoadout("loop", { preload = { "loop" } }))
            assert.is_false(CogineLoadout_Load("loop", true))
        end)

        it("should pass (loadout, name) to gate handlers and obey strict false only", function()
            local seenLoadout, seenName
            local handler = function(loadoutArg, nameArg)
                seenLoadout, seenName = loadoutArg, nameArg
                return nil
            end
            Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", handler)

            assert.is_true(CogineLoadout_DefineLoadout("eventtest", {}))
            assert.is_true(CogineLoadout_Load("eventtest"))
            assert.is_table(seenLoadout)
            assert.equals("eventtest", seenName)

            local veto = function()
                return false
            end
            Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", veto)
            assert.is_true(CogineLoadout_DefineLoadout("vetoed", {}))
            Cogine_SetLastError("unchanged")
            assert.is_false(CogineLoadout_Load("vetoed"))
            assert.equals("unchanged", Cogine_GetLastError())
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["vetoed"].__enabled)

            Cogine_UnregisterEvent("COGINELOADOUT_LOADOUT_LOAD", veto)
            assert.is_true(CogineLoadout_Load("vetoed"))
        end)

        it("should catch exceptions from external gate listeners and report COGINE_ERROR", function()
            Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", function()
                error("external gate exploded")
            end)
            assert.is_true(CogineLoadout_DefineLoadout("safe", {}))

            assert.has_no.errors(function()
                assert.is_false(CogineLoadout_Load("safe"))
            end)
            assert.is_truthy(string.find(Cogine_GetLastError(), "external gate exploded", 1, true))
            assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["safe"].__enabled)
        end)
    end)

    describe("filter registration and checking", function()
        it("should validate filter names and handlers and reject duplicates", function()
            local fn = function()
                return true
            end
            assert.is_false(CogineLoadout_RegisterFilter("", fn))
            assert.is_false(CogineLoadout_RegisterFilter(nil, fn))
            assert.is_false(CogineLoadout_RegisterFilter("bad", "not a function"))
            assert.is_true(CogineLoadout_RegisterFilter("ok", fn))
            assert.is_false(CogineLoadout_RegisterFilter("ok", fn))
            assert.is_truthy(string.find(Cogine_GetLastError(), "already registered", 1, true))
        end)

        it("should handle nil, non-table, unknown, and invalid-argument filters", function()
            assert.is_true(_CogineLoadout_CheckFilters(nil))
            assert.is_false(_CogineLoadout_CheckFilters("bad"))

            assert.is_false(_CogineLoadout_CheckFilters({ unregistered_filter = {} }))
            assert.is_truthy(string.find(Cogine_GetLastError(), "unregistered_filter", 1, true))

            local called = false
            assert.is_true(CogineLoadout_RegisterFilter("typed", function(args)
                called = true
                return type(args) == "table" and next(args) == nil
            end))
            assert.is_false(_CogineLoadout_CheckFilters({ typed = "not-a-table" }))
            assert.is_false(called)
            assert.is_true(_CogineLoadout_CheckFilters({ typed = {} }))
            assert.is_true(called)
        end)

        it("should short-circuit handler calls after rejection and normalize return types", function()
            local calls = 0
            for index = 1, 6 do
                assert.is_true(CogineLoadout_RegisterFilter("f" .. index, function()
                    calls = calls + 1
                    return false
                end))
            end
            assert.is_false(_CogineLoadout_CheckFilters({ f1 = {}, f2 = {}, f3 = {}, f4 = {}, f5 = {}, f6 = {} }))
            assert.equals(1, calls)

            assert.is_true(CogineLoadout_RegisterFilter("nilret", function()
                return nil
            end))
            assert.is_false(_CogineLoadout_CheckFilters({ nilret = {} }))
            assert.is_true(CogineLoadout_RegisterFilter("truthy", function()
                return "nonempty"
            end))
            local result = _CogineLoadout_CheckFilters({ truthy = {} })
            assert.is_true(result == true)
        end)

        it("should catch filter exceptions via pcall and report COGINE_ERROR", function()
            assert.is_true(CogineLoadout_RegisterFilter("buggy", function()
                error("broken filter")
            end))
            assert.has_no.errors(function()
                assert.is_false(_CogineLoadout_CheckFilters({ buggy = {} }))
            end)
            assert.is_truthy(string.find(Cogine_GetLastError(), "broken filter", 1, true))

            loadGate()
            assert.is_true(CogineLoadout_DefineLoadout("usesbuggy", { filters = { buggy = {} } }))
            assert.is_false(CogineLoadout_Load("usesbuggy"))
        end)
    end)
end)
