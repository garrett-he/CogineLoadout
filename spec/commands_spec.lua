local helper = dofile("spec/helper.lua")

describe("loadout commands", function()
    local savedGlobals
    local warnings
    local infos

    before_each(function()
        savedGlobals = {}
        for key, value in pairs(_G) do
            savedGlobals[key] = value
        end

        warnings = {}
        infos = {}
        _G.print = function() end

        helper.loadCogineLibs()
        _G.CogineLoadoutDB = nil
        assert(loadfile("lib/loadout.lua"))()

        _G.Cogine_PrintWarning = function(text, ...)
            warnings[#warnings + 1] = select("#", ...) > 0 and string.format(text, ...) or tostring(text)
        end
        _G.Cogine_PrintInfo = function(text, ...)
            infos[#infos + 1] = select("#", ...) > 0 and string.format(text, ...) or tostring(text)
        end

        assert(loadfile("etc/commands.lua"))()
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

    it("should print loadout subcommands with header and sorted names", function()
        Cogine_RegisterCommand("loadout zebra", "Zebra help", function() end)
        Cogine_RegisterCommand("loadout alpha", "Alpha help", function() end)
        Cogine_RegisterCommand("loadoutx excluded", "Excluded help", function() end)

        assert.is_true(Cogine_ExecuteString("loadout"))
        assert.same({
            "CogineLoadout subcommands:",
            "loadout alpha: Alpha help",
            "loadout enable: Load the specified loadout",
            "loadout list: List all defined loadouts",
            "loadout zebra: Zebra help"
        }, infos)
    end)

    it("should list defined loadouts sorted with Enabled and Disabled status", function()
        assert.is_true(CogineLoadout_DefineLoadout("zeta", {}))
        assert.is_true(CogineLoadout_DefineLoadout("alpha", {}))
        assert.is_true(CogineLoadout_Load("alpha"))
        infos = {}

        assert.is_true(Cogine_ExecuteString("loadout list"))
        assert.same({
            "alpha: |cff00ff00Enabled|r",
            "zeta: |cffff0000Disabled|r"
        }, infos)
    end)

    it("should execute loadout enable name=... through Cogine parser", function()
        assert.is_true(CogineLoadout_DefineLoadout("test", {
            commands = { "loadout list" }
        }))
        assert.is_true(CogineLoadout_DefineLoadout("my build", {}))

        assert.is_true(Cogine_ExecuteString("loadout enable name=test"))
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["test"].__enabled)
        assert.is_true(CogineLoadoutDB["test"])

        assert.is_true(Cogine_ExecuteString('loadout enable name="my build"'))
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["my build"].__enabled)
    end)

    it("should warn on missing name without touching last error or throwing", function()
        local handler = Cogine_GetAllRegisteredCommands()["loadout enable"].handler
        Cogine_SetLastError("sentinel")

        assert.has_no.errors(function()
            assert.is_true(Cogine_ExecuteString("loadout enable"))
            handler(nil)
            handler("not a table")
        end)

        assert.same({
            "Missing required argument 'name'.",
            "Missing required argument 'name'.",
            "Missing required argument 'name'."
        }, warnings)
        assert.equals("sentinel", Cogine_GetLastError())
        assert.is_nil(next(CogineLoadoutDB))
    end)

    it("should warn on non-string or empty name without touching last error", function()
        Cogine_SetLastError("sentinel")

        assert.has_no.errors(function()
            assert.is_true(Cogine_ExecuteString("loadout enable name=123"))
            assert.is_true(Cogine_ExecuteString("loadout enable name=true"))
            assert.is_true(Cogine_ExecuteString('loadout enable name=""'))
        end)

        assert.same({
            "Argument 'name' must be a non-empty string.",
            "Argument 'name' must be a non-empty string.",
            "Argument 'name' must be a non-empty string."
        }, warnings)
        assert.equals("sentinel", Cogine_GetLastError())
        assert.is_nil(next(CogineLoadoutDB))
    end)

    it("should include loadout commands in Cogine help listing", function()
        assert(loadfile(helper.cogineRoot() .. "/etc/commands.lua"))()

        assert.is_true(Cogine_ExecuteString("help"))
        local joined = table.concat(infos, "\n")
        assert.is_truthy(string.find(joined, "loadout enable: Load the specified loadout", 1, true))
        assert.is_truthy(string.find(joined, "loadout list: List all defined loadouts", 1, true))
        assert.is_truthy(string.find(joined, "help: Show registered commands", 1, true))
    end)
end)
