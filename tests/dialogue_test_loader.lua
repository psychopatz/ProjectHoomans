-- Standalone Lua test helper that loads self-registering Dialogue packs
-- (mirroring Project Zomboid Build 42's automatic shared/ directory loader).
local M = {}
M._loaded = false

local CORE_PACKS = {
    "PsychopatzCore/Dialogue/Social/env_hooks",
    "PsychopatzCore/Dialogue/Social/opening",
    "PsychopatzCore/Dialogue/Social/actor_intro",
    "PsychopatzCore/Dialogue/Social/faction_intro",
    "PsychopatzCore/Dialogue/Social/farewell",
    "PsychopatzCore/Dialogue/Social/interjections",
    "PsychopatzCore/Dialogue/Social/social_acts",
    "PsychopatzCore/Dialogue/Social/social_events",
    "PsychopatzCore/Dialogue/Social/knowledge",
    "PsychopatzCore/Dialogue/Social/memory_gossip",
    "PsychopatzCore/Dialogue/Social/exchanges",
}

local PH_PACKS = {
    "PNC/Dialogue/Social/group_banter",
    "PNC/Dialogue/Social/lifecycle_and_core",
    "PNC/Dialogue/Social/conflict_and_reactions",
    "PNC/Dialogue/Social/gossip_and_media",
    "PNC/Dialogue/Social/encounters_and_loot",
    "PNC/Dialogue/Social/misc_and_integrations",
    "PNC/Dialogue/Questions/qa",
    "PNC/Dialogue/Needs/survival_needs",
    "PNC/Dialogue/Needs/health_and_knox",
    "PNC/Dialogue/Commands/orders",
    "PNC/Dialogue/Commands/tasks_and_tools",
    "PNC/Dialogue/Commands/exchanges",
    "PNC/Dialogue/UI/suggestion_labels",
    "PNC/Dialogue/Combat/callouts_and_horde",
    "PNC/Dialogue/Combat/wounds_and_kills",
    "PNC/Dialogue/World/crisis_and_encounters",
    "PNC/Dialogue/World/weather_and_rooms",
    "PNC/Dialogue/World/events_and_media",
    "PNC/Dialogue/Stories/encounters",
    "PNC/Dialogue/Stories/gossip",
    "PNC/Dialogue/Stories/world_and_camp",
    "PNC/Dialogue/Stories/social_exchanges",
}

function M.loadAll(opts)
    local roots = {
        "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/42.23/media/lua/shared/?.lua",
        "/home/psychopatz/Zomboid/Workshop/psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua",
        "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/42.23/media/lua/shared/?.lua",
        "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans/common/media/lua/shared/?.lua",
    }
    for i = 1, #roots do
        if not string.find(package.path, roots[i], 1, true) then
            package.path = roots[i] .. ";" .. package.path
        end
    end
    local needsReload = not (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue)
    if needsReload then
        package.loaded["PsychopatzCore/ConvoEngine/Dialogue"] = nil
        package.loaded["PsychopatzCore/ConvoEngine/DialogueStories"] = nil
        for i = 1, #CORE_PACKS do package.loaded[CORE_PACKS[i]] = nil end
        for i = 1, #PH_PACKS do package.loaded[PH_PACKS[i]] = nil end
        package.loaded["PNC/Dialogue/Compat/bandits"] = nil
        package.loaded["PNC/Dialogue/Compat/companion_dogs"] = nil
        package.loaded["PNC/Dialogue/Compat/necroa"] = nil
        package.loaded["PNC/Dialogue/Compat/projectalife"] = nil
    end
    local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
    local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
    if needsReload or not M._loaded then
        for i = 1, #CORE_PACKS do
            require(CORE_PACKS[i])
        end
        for i = 1, #PH_PACKS do
            require(PH_PACKS[i])
        end
        if type(opts) == "table" and opts.includeCompat == true then
            require "PNC/Dialogue/Compat/bandits"
            require "PNC/Dialogue/Compat/companion_dogs"
            require "PNC/Dialogue/Compat/necroa"
            require "PNC/Dialogue/Compat/projectalife"
        end
    elseif type(opts) == "table" and opts.includeCompat == true then
        require "PNC/Dialogue/Compat/bandits"
        require "PNC/Dialogue/Compat/companion_dogs"
        require "PNC/Dialogue/Compat/necroa"
        require "PNC/Dialogue/Compat/projectalife"
    end
    M._loaded = true
    return {
        errors = (Dialogue._diagnostics and Dialogue._diagnostics.errors) or {},
        warnings = (Dialogue._diagnostics and Dialogue._diagnostics.warnings) or {},
        storyErrors = (Stories._diagnostics and Stories._diagnostics.errors) or {},
        storyWarnings = (Stories._diagnostics and Stories._diagnostics.warnings) or {},
    }
end

return M
