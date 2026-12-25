--[[
    PNC NPC Voice Catalog shim over PsychopatzCore.Voice.Catalog.
    Semantic events live in Core so PH and DT share one catalog;
    PH retains its snapshot/animation trigger rules here.
]]

require "PsychopatzCore/Voice/PsychopatzVoiceCatalog"

PNC = PNC or {}
PNC.NPCVoice = PNC.NPCVoice or {}
PNC.NPCVoice.Catalog = PNC.NPCVoice.Catalog or {}

local Catalog = PNC.NPCVoice.Catalog
local CoreCatalog = PsychopatzCore.Voice.Catalog

Catalog.Events = CoreCatalog.Events

-- Snapshot/animation trigger rules specific to ProjectHoomans presence sync.
Catalog.TriggerRules = {
    {
        id = "animation.sneeze",
        eventID = "respiratory.sneeze_light",
        match = {
            fields = {
                "visualState.anim",
                "visualState.sceneBump",
                "visualState.specialAnim",
            },
            values = { "sneeze" },
            mode = "contains",
        },
        chancePercent = 20,
        cooldown = 5.0,
    },
    {
        id = "animation.cough",
        eventID = "respiratory.cough",
        match = {
            fields = {
                "visualState.anim",
                "visualState.sceneBump",
                "visualState.specialAnim",
            },
            values = { "cough" },
            mode = "contains",
        },
        chancePercent = 20,
        cooldown = 5.0,
    },
    {
        id = "state.bandage",
        eventID = "action.bandage",
        match = {
            fields = {
                "treatmentState.phase",
                "visualState.anim",
                "visualState.sceneBump",
                "visualState.specialAnim",
            },
            values = { "bandaging", "bandage" },
            mode = "contains",
        },
        keyFields = {
            "treatmentState.partId",
            "treatmentState.startedAt",
            "visualState.sceneId",
            "visualState.sceneRevision",
            "visualState.scenePlaybackRevision",
            "visualState.sceneStepId",
            "visualState.sceneStepStartedAt",
            "visualState.anim",
            "visualState.sceneBump",
            "visualState.specialAnim",
        },
        chancePercent = 80,
        cooldown = 1.0,
    },
    {
        id = "state.sleep",
        eventID = "action.sleep",
        match = {
            fields = {
                "visualState.anim",
                "visualState.sceneBump",
                "visualState.specialAnim",
            },
            values = { "sleep" },
            mode = "contains",
        },
        cooldown = 2.0,
    },
    {
        id = "effort.climb_window",
        eventID = "effort.climb_window",
        match = {
            fields = { "visualState.anim", "visualState.specialAnim" },
            values = { "climbwindow", "vaultwindow" },
            mode = "contains",
        },
        chancePercent = 55,
        cooldown = 2.0,
    },
    {
        id = "effort.jump",
        eventID = "effort.jump_low",
        match = {
            fields = { "visualState.anim", "visualState.specialAnim" },
            values = { "climbfence", "jumpover" },
            mode = "contains",
        },
        chancePercent = 45,
        cooldown = 2.0,
    },
    {
        id = "action.vomit",
        eventID = "action.vomit",
        match = {
            fields = { "visualState.anim", "visualState.sceneBump", "visualState.specialAnim" },
            values = { "vomit" },
            mode = "contains",
        },
        cooldown = 4.0,
    },
    {
        id = "action.smoke",
        eventID = "action.smoke",
        match = {
            fields = { "visualState.anim", "visualState.sceneBump", "visualState.specialAnim" },
            values = { "smoke" },
            mode = "contains",
        },
        chancePercent = 35,
        cooldown = 6.0,
    },
}

Catalog.AnimationTriggers = Catalog.TriggerRules

function Catalog.Get(eventID)
    return CoreCatalog.Get(eventID)
end

function Catalog.All()
    return CoreCatalog.All()
end

function Catalog.GetAnimationTriggers()
    return Catalog.TriggerRules
end

function Catalog.GetTriggerRules()
    return Catalog.TriggerRules
end

return Catalog
