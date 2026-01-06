-- Frame that enables autoloaded loadouts on initial login and UI reload
local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

frame:SetScript("OnEvent", function(self, _, isInitialLogin, isReloadingUi)
    if isInitialLogin or isReloadingUi then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")

        local loadouts = CogineLoadout_GetAllDefinedLoadouts()
        for name, loadout in pairs(loadouts) do
            if loadout["autoEnable"] or CogineLoadoutDB[name] then
                local ok, loaded = pcall(CogineLoadout_Load, name)
                if not ok or not loaded or not loadout["__enabled"] then
                    Cogine_PrintWarning("Loadout '%s' was not enabled.", name)
                end
            end
        end
    end
end)
