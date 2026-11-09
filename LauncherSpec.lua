-- Entry points of the standalone Watch window (/zwatch) and setup wizard (/zwatch config).
local _, ns = ...
local function slash(argument)
    local handler = _G.SlashCmdList and _G.SlashCmdList.ZENIALWATCH
    if type(handler) == "function" then handler(argument) end
end
ns.LauncherSpec = {
    openSettings = function()
        -- /zwatch toggles; never close a window that is already open.
        local frame = _G.ZenialWatchSettings
        if frame and frame.IsShown and frame:IsShown() then return end
        slash("")
    end,
    openWizard = function() slash("config") end,
}
