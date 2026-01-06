local helper = dofile("spec/helper.lua")

describe("built-in filters", function()
    local savedGlobals

    local function loadGateAndAddon()
        assert(loadfile("etc/events.lua"))()
    end

    before_each(function()
        savedGlobals = {}
        for key, value in pairs(_G) do
            savedGlobals[key] = value
        end

        _G.print = function() end
        _G.tContains = function(list, value)
            for _, item in ipairs(list) do
                if item == value then
                    return true
                end
            end
            return false
        end
        _G.UnitClass = function()
            return "Warrior", "WARRIOR"
        end
        _G.UnitName = function()
            return "Tester", ""
        end
        _G.IsInInstance = function()
            return false, "none"
        end
        _G.UnitRace = function()
            return "Human"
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

        helper.loadCogineLibs()
        _G.CogineLoadoutDB = nil
        assert(loadfile("lib/loadout.lua"))()
        assert(loadfile("etc/filters.lua"))()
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

    it("should match classes by localized name or English token", function()
        assert.is_true(_CogineLoadout_CheckFilters({ classes = { "Warrior" } }))
        assert.is_true(_CogineLoadout_CheckFilters({ classes = { "WARRIOR" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ classes = { "Mage", "MAGE" } }))

        _G.UnitClass = function()
            return "战士", "WARRIOR"
        end
        assert.is_true(_CogineLoadout_CheckFilters({ classes = { "战士" } }))
        assert.is_true(_CogineLoadout_CheckFilters({ classes = { "WARRIOR" } }))

        _G.UnitClass = function()
            return nil, nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ classes = { "Warrior" } }))
        _G.UnitClass = nil
        assert.is_false(_CogineLoadout_CheckFilters({ classes = { "Warrior" } }))
    end)

    it("should match characters without trailing spaces and reject empty names", function()
        _G.UnitName = function()
            return "Tester", nil
        end
        assert.is_true(_CogineLoadout_CheckFilters({ characters = { "Tester" } }))

        _G.UnitName = function()
            return "Tester", ""
        end
        assert.is_true(_CogineLoadout_CheckFilters({ characters = { "Tester" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ characters = { "Tester " } }))

        _G.UnitName = function()
            return "Tester", "Argent Dawn"
        end
        assert.is_true(_CogineLoadout_CheckFilters({ characters = { "Tester Argent Dawn" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ characters = { "Tester" } }))

        _G.UnitName = function()
            return "", "Realm"
        end
        assert.is_false(_CogineLoadout_CheckFilters({ characters = { " Realm", "Realm" } }))

        _G.UnitName = function()
            return nil, nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ characters = { "Tester" } }))
    end)

    it("should match instances by instanceType and handle nil", function()
        _G.IsInInstance = function()
            return true, "party"
        end
        assert.is_true(_CogineLoadout_CheckFilters({ instances = { "party" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ instances = { "raid" } }))

        _G.IsInInstance = function()
            return false, nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ instances = { "none" } }))
    end)

    it("should match localized race names", function()
        assert.is_true(_CogineLoadout_CheckFilters({ races = { "Human" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ races = { "Orc" } }))

        _G.UnitRace = function()
            return "人类"
        end
        assert.is_true(_CogineLoadout_CheckFilters({ races = { "人类" } }))

        _G.UnitRace = function()
            return nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ races = { "Human" } }))
    end)

    it("should match realm names and handle nil", function()
        assert.is_true(_CogineLoadout_CheckFilters({ realms = { "TestRealm" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ realms = { "Other" } }))

        _G.GetRealmName = function()
            return nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ realms = { "TestRealm" } }))
    end)

    it("should match specialization names safely on missing API or index", function()
        assert.is_true(_CogineLoadout_CheckFilters({ talents = { "Fury" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ talents = { "Arms" } }))

        _G.GetSpecialization = function()
            return nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ talents = { "Fury" } }))

        _G.GetSpecialization = nil
        assert.has_no.errors(function()
            assert.is_false(_CogineLoadout_CheckFilters({ talents = { "Fury" } }))
        end)

        _G.GetSpecialization = function()
            return 1
        end
        _G.GetSpecializationInfo = nil
        assert.has_no.errors(function()
            assert.is_false(_CogineLoadout_CheckFilters({ talents = { "Fury" } }))
        end)

        _G.GetSpecializationInfo = function()
            return 62
        end
        assert.is_false(_CogineLoadout_CheckFilters({ talents = { "Fury" } }))
    end)

    it("should match numeric expansion levels only", function()
        assert.is_true(_CogineLoadout_CheckFilters({ expansions = { 11 } }))
        assert.is_false(_CogineLoadout_CheckFilters({ expansions = { "11" } }))
        assert.is_false(_CogineLoadout_CheckFilters({ expansions = { 10 } }))

        _G.GetExpansionLevel = function()
            return nil
        end
        assert.is_false(_CogineLoadout_CheckFilters({ expansions = { 11 } }))
    end)

    it("should gate CogineLoadout_Load through etc/events.lua and reject non-table loadouts", function()
        loadGateAndAddon()

        assert.is_true(CogineLoadout_DefineLoadout("mageOnly", {
            filters = { classes = { "Mage" } },
            commands = {}
        }))
        Cogine_SetLastError("no-error")
        assert.is_false(CogineLoadout_Load("mageOnly"))
        assert.is_false(CogineLoadout_GetAllDefinedLoadouts()["mageOnly"].__enabled)
        assert.equals("no-error", Cogine_GetLastError())

        assert.is_true(CogineLoadout_DefineLoadout("warriorOk", {
            filters = { classes = { "WARRIOR" } }
        }))
        assert.is_true(CogineLoadout_Load("warriorOk"))
        assert.is_true(CogineLoadout_GetAllDefinedLoadouts()["warriorOk"].__enabled)

        assert.is_false(Cogine_RaiseEvent("COGINELOADOUT_LOADOUT_LOAD", "not-a-table"))
    end)
end)
