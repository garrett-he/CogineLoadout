-- Print loadout subcommands in alphabetical order
Cogine_RegisterCommand("loadout", "Show loadout subcommands", function()
    Cogine_PrintInfo("CogineLoadout subcommands:")

    local all = Cogine_GetAllRegisteredCommands()
    local names = {}

    for name in pairs(all) do
        if string.sub(name, 1, 8) == "loadout " then
            names[#names + 1] = name
        end
    end
    table.sort(names)

    for _, name in ipairs(names) do
        Cogine_PrintInfo("%s: %s", name, tostring(all[name].help))
    end
end)

-- List defined loadouts and their enabled state in alphabetical order
Cogine_RegisterCommand("loadout list", "List all defined loadouts", function()
    local loadouts = CogineLoadout_GetAllDefinedLoadouts()
    local names = {}

    for name in pairs(loadouts) do
        names[#names + 1] = name
    end
    table.sort(names)

    for _, name in ipairs(names) do
        local status = loadouts[name]["__enabled"] and "|cff00ff00Enabled|r" or "|cffff0000Disabled|r"
        Cogine_PrintInfo("%s: %s", name, status)
    end
end)

-- Remember and enable a loadout by name
Cogine_RegisterCommand("loadout enable", "Load the specified loadout", function(args)
    if type(args) ~= "table" then
        args = {}
    end

    local name = args["name"]
    if name == nil then
        Cogine_PrintWarning("Missing required argument 'name'.")
        return
    end
    if type(name) ~= "string" or name == "" then
        Cogine_PrintWarning("Argument 'name' must be a non-empty string.")
        return
    end

    CogineLoadout_Enable(name)
end)
