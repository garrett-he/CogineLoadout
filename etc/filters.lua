-- Match the player's localized class name or uppercase English class token
CogineLoadout_RegisterFilter("classes", function(args)
    if type(args) ~= "table" or type(UnitClass) ~= "function" then
        return false
    end

    local localizedName, englishToken = UnitClass("player")
    if localizedName ~= nil and tContains(args, localizedName) then
        return true
    end
    if englishToken ~= nil and tContains(args, englishToken) then
        return true
    end
    return false
end)

-- Match the player's character name, including realm/second name only when non-empty
CogineLoadout_RegisterFilter("characters", function(args)
    if type(args) ~= "table" or type(UnitName) ~= "function" then
        return false
    end

    local firstName, lastName = UnitName("player")
    if type(firstName) ~= "string" or firstName == "" then
        return false
    end

    local fullName = firstName
    if type(lastName) == "string" and lastName ~= "" then
        fullName = firstName .. " " .. lastName
    end

    return tContains(args, fullName) and true or false
end)

-- Match the current instance type (second return of IsInInstance)
CogineLoadout_RegisterFilter("instances", function(args)
    if type(args) ~= "table" or type(IsInInstance) ~= "function" then
        return false
    end

    local _, instanceType = IsInInstance()
    if instanceType == nil then
        return false
    end

    return tContains(args, instanceType) and true or false
end)

-- Match the player's localized race name
CogineLoadout_RegisterFilter("races", function(args)
    if type(args) ~= "table" or type(UnitRace) ~= "function" then
        return false
    end

    local raceName = UnitRace("player")
    if raceName == nil then
        return false
    end

    return tContains(args, raceName) and true or false
end)

-- Match the current realm name
CogineLoadout_RegisterFilter("realms", function(args)
    if type(args) ~= "table" or type(GetRealmName) ~= "function" then
        return false
    end

    local realmName = GetRealmName()
    if realmName == nil then
        return false
    end

    return tContains(args, realmName) and true or false
end)

-- Match the player's specialization name, safely returning false on unsupported clients
CogineLoadout_RegisterFilter("talents", function(args)
    if type(args) ~= "table" then
        return false
    end
    if type(GetSpecialization) ~= "function" or type(GetSpecializationInfo) ~= "function" then
        return false
    end

    local index = GetSpecialization()
    if index == nil then
        return false
    end

    local _, specName = GetSpecializationInfo(index)
    if specName == nil then
        return false
    end

    return tContains(args, specName) and true or false
end)

-- Match the current numeric expansion level (arguments must be numbers)
CogineLoadout_RegisterFilter("expansions", function(args)
    if type(args) ~= "table" or type(GetExpansionLevel) ~= "function" then
        return false
    end

    local level = GetExpansionLevel()
    if level == nil then
        return false
    end

    return tContains(args, level) and true or false
end)
