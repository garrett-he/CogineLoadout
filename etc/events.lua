-- Veto loadout enabling when a filter rejects
Cogine_RegisterEvent("COGINELOADOUT_LOADOUT_LOAD", function(loadout)
    if type(loadout) == "table" then
        return _CogineLoadout_CheckFilters(loadout["filters"])
    end
    return false
end)
