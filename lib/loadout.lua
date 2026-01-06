-- Manually enabled loadouts, saved per character
if not CogineLoadoutDB then
    CogineLoadoutDB = {}
end

-- Defined loadouts keyed by name (records are internal shallow copies)
local definedLoadouts = {}

-- Registered filter handlers keyed by filter name
local loadoutFilters = {}

-- Loadouts currently being loaded, used to detect preload cycles
local loadingLoadouts = {}

local CONTAINER_FIELDS = { "filters", "preload", "commands" }

local function reportError(text, ...)
    Cogine_RaiseEvent("COGINE_ERROR", text, ...)
end

local function isNonEmptyString(value)
    return type(value) == "string" and value ~= ""
end

local function copyArray(list)
    local copy = {}
    for index, value in ipairs(list) do
        copy[index] = value
    end
    return copy
end

-- Define a loadout with optional filters, preload, commands and autoEnable fields
CogineLoadout_DefineLoadout = function(name, loadout)
    if not isNonEmptyString(name) then
        reportError("Loadout name must be a non-empty string.")
        return false
    end
    if type(loadout) ~= "table" then
        reportError("Loadout '%s' definition must be a table.", name)
        return false
    end
    if definedLoadouts[name] then
        reportError("Loadout '%s' already exists.", name)
        return false
    end

    for _, field in ipairs(CONTAINER_FIELDS) do
        if loadout[field] ~= nil and type(loadout[field]) ~= "table" then
            reportError("Loadout '%s' field '%s' must be a table.", name, field)
            return false
        end
    end

    local copy = {}
    for key, value in pairs(loadout) do
        copy[key] = value
    end
    if loadout["preload"] then
        copy["preload"] = copyArray(loadout["preload"])
    end
    if loadout["commands"] then
        copy["commands"] = copyArray(loadout["commands"])
    end
    copy["__enabled"] = false

    definedLoadouts[name] = copy
    return true
end

-- Remove a defined loadout, its saved manual-enable flag, and any loading marker
CogineLoadout_UndefineLoadout = function(name)
    if not isNonEmptyString(name) then
        reportError("Loadout name must be a non-empty string.")
        return false
    end
    if not definedLoadouts[name] then
        reportError("Loadout '%s' not defined yet.", name)
        return false
    end

    definedLoadouts[name] = nil
    CogineLoadoutDB[name] = nil
    loadingLoadouts[name] = nil
    return true
end

-- Return a shallow copy of the name-to-record map
CogineLoadout_GetAllDefinedLoadouts = function()
    local copy = {}
    for name, loadout in pairs(definedLoadouts) do
        copy[name] = loadout
    end
    return copy
end

-- Remember a loadout as manually enabled per character and load it immediately
CogineLoadout_Enable = function(name)
    if not isNonEmptyString(name) then
        reportError("Loadout name must be a non-empty string.")
        return false
    end
    if not definedLoadouts[name] then
        reportError("Loadout '%s' not defined yet.", name)
        return false
    end

    CogineLoadoutDB[name] = true
    return CogineLoadout_Load(name)
end

-- Register a custom loadout filter handler
CogineLoadout_RegisterFilter = function(name, handler)
    if not isNonEmptyString(name) then
        reportError("Filter name must be a non-empty string.")
        return false
    end
    if type(handler) ~= "function" then
        reportError("Filter '%s' handler must be a function.", name)
        return false
    end
    if loadoutFilters[name] then
        reportError("Loadout filter '%s' already registered.", name)
        return false
    end

    loadoutFilters[name] = handler
    return true
end

-- Check all configured filters, returning strict false when any filter rejects
_CogineLoadout_CheckFilters = function(filters)
    if filters == nil then
        return true
    end
    if type(filters) ~= "table" then
        reportError("Loadout filters must be a table.")
        return false
    end

    local result = true

    for name, args in pairs(filters) do
        local handler = loadoutFilters[name]

        if not handler then
            reportError("Loadout filter '%s' not registered yet.", name)
            result = false
        elseif args ~= nil and type(args) ~= "table" then
            reportError("Arguments for filter '%s' must be a table.", name)
            result = false
        elseif result then
            local ok, passed = pcall(handler, args or {})
            if not ok then
                reportError("Loadout filter '%s' failed: %s", name, tostring(passed))
                result = false
            else
                result = passed and true or false
            end
        end
    end

    return result and true or false
end

-- Load a loadout: gate event, preload chain, then sequential commands
CogineLoadout_Load = function(name, force)
    if not isNonEmptyString(name) then
        reportError("Loadout name must be a non-empty string.")
        return false
    end

    local loadout = definedLoadouts[name]
    if not loadout then
        reportError("Loadout '%s' not defined yet.", name)
        return false
    end
    if loadout["__enabled"] then
        return true
    end
    if loadingLoadouts[name] then
        reportError("Circular preload detected for loadout '%s'.", name)
        return false
    end

    if not force then
        local ok, allowed = pcall(Cogine_RaiseEvent, "COGINELOADOUT_LOADOUT_LOAD", loadout, name)
        if not ok then
            reportError("Load gate event failed for loadout '%s': %s", name, tostring(allowed))
            return false
        end
        if allowed == false then
            return false
        end
    end

    loadingLoadouts[name] = true

    if loadout["preload"] then
        for _, preloadName in ipairs(loadout["preload"]) do
            if not CogineLoadout_Load(preloadName, force) then
                loadingLoadouts[name] = nil
                return false
            end
        end
    end

    local failures = 0
    if loadout["commands"] then
        for _, str in ipairs(loadout["commands"]) do
            if not Cogine_ExecuteString(str) then
                failures = failures + 1
            end
        end
    end

    loadingLoadouts[name] = nil
    loadout["__enabled"] = true

    if failures > 0 then
        Cogine_PrintWarning("%d command(s) in loadout '%s' failed or were skipped.", failures, name)
    end
    Cogine_PrintInfo("Loadout '%s' enabled.", name)
    return true
end
