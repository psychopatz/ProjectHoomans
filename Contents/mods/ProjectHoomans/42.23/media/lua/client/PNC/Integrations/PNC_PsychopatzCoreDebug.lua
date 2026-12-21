-- PsychopatzCore is a required mod dependency. Let load failures surface
-- directly so an animation API or UI regression is diagnosable.
require "PsychopatzCore/UI/PsychopatzDebugHubWindow"
if not (PsychopatzCore and PsychopatzCore.DebugHub) then
    return
end

local function resolveText(value, key, fallback)
    if value and value ~= "" and value ~= key then
        return value
    end
    return fallback
end

local function translateHubText(key, fallback)
    local translation = PNC and PNC.Translation
    local value = translation and translation.GetKey
        and translation.GetKey(key, fallback) or fallback
    return resolveText(value, key, fallback)
end

require "PNC/Integrations/PNC_ConvoInspectorProvider"
require "PNC/Integrations/PNC_CoreActorUIBridge"

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.socialDirectorAudit",
    source = "Project Hoomans",
    surface = "global",
    order = 204,
    title = translateHubText("UI_PNC_DebugHub_SocialDirectorAudit_Title",
        "Convo & Beats Inspector (Unified)"),
    description = translateHubText(
        "UI_PNC_DebugHub_SocialDirectorAudit_Description",
        "Opens the unified PsychopatzCore Convo & Beats Inspector (Live Feed, Detected Dialogues, and Beats Brain)."),
    available = function()
        return PNC and PNC.Client and PNC.Client.CanUseDebug and PNC.Client.CanUseDebug()
    end,
    action = function()
        if PsychopatzCore and PsychopatzCore.ConvoInspectorUI
            and type(PsychopatzCore.ConvoInspectorUI.Open) == "function"
        then
            return PsychopatzCore.ConvoInspectorUI.Open() ~= nil
        end
        return PNC.SemanticSocialDirectorDebugUI and PNC.SemanticSocialDirectorDebugUI.Open() ~= nil
    end,
})

if PNC and PNC.ConversationDebugUI and PNC.ConversationDebugUI.Toggle then
    PsychopatzCore.DebugHub.RegisterTool({
        id = "pnc.conversations",
        source = "Project Hoomans",
        order = 205,
        title = translateHubText("UI_PNC_DebugHub_ConversationBlocks_Title",
            "Conversation Graph Inspector"),
        description = translateHubText(
            "UI_PNC_DebugHub_ConversationBlocks_Description",
            "Inspect registered conversation graphs, gates, translations, deterministic rolls, and sandbox effects."),
        available = function()
            return PNC.ConversationDebugUI.Toggle
                and PNC.Client and PNC.Client.CanUseDebug
                and PNC.Client.CanUseDebug()
        end,
        action = function() PNC.ConversationDebugUI.Toggle() end,
    })
end

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.beatDebug",
    source = "Project Hoomans",
    order = 205.5,
    title = translateHubText("UI_PNC_DebugHub_BeatDebug_Title",
        "ConvoEngine Beat Lab"),
    description = translateHubText(
        "UI_PNC_DebugHub_BeatDebug_Description",
        "Inspect live ConvoEngine beat usage and cached variables, or assign nearby NPCs and the player to execute beats on demand."),
    available = function()
        return PNC
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        if PsychopatzCore and PsychopatzCore.ConvoInspectorUI
            and type(PsychopatzCore.ConvoInspectorUI.Open) == "function"
        then
            local win = PsychopatzCore.ConvoInspectorUI.Open()
            if win and type(win.setTab) == "function" then win:setTab("dialogues") end
            return
        end
        require "PNC/UI/ConvoEngine/PNC_BeatDebugWindow"
        if PNC.BeatDebugUI and PNC.BeatDebugUI.Toggle then
            PNC.BeatDebugUI.Toggle()
        end
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.audio",
    source = "Project Hoomans",
    order = 206,
    title = translateHubText("UI_PNC_DebugHub_Audio_Title", "Audio Preview"),
    description = translateHubText("UI_PNC_DebugHub_Audio_Description",
        "Preview player voice aliases and registered game sound effects."),
    available = function()
        return PNC
            and PNC.AudioDebugUI
            and PNC.AudioDebugUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.AudioDebugUI.Toggle()
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.animationStudio",
    source = "Project Hoomans",
    order = 207,
    title = translateHubText("UI_PNC_DebugHub_AnimationStudio_Title",
        "Animation Studio"),
    description = translateHubText(
        "UI_PNC_DebugHub_AnimationStudio_Description",
        "Unified Clips (Player & NPC), Single-NPC & Multi-Actor Scenes, and Props & Firearm Anchors."),
    available = function()
        return PNC
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        require "PNC/UI/AnimationStudio/PNC_AnimationStudio"
        if PNC.AnimationStudio and PNC.AnimationStudio.Open then
            PNC.AnimationStudio.Open(nil, "clips", "player")
        end
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.perception",
    source = "Project Hoomans",
    order = 208,
    title = translateHubText("UI_PNC_DebugHub_Perception_Title",
        "Perception Inspector"),
    description = translateHubText(
        "UI_PNC_DebugHub_Perception_Description",
        "Inspect client-visible objects, semantic names, usable surfaces, rooms, campfire zones, and camp-site resolution without sending search requests."),
    available = function()
        return PNC
            and PNC.PerceptionDebug
            and PNC.PerceptionDebug.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.PerceptionDebug.Toggle()
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.npcMonitor",
    source = "Project Hoomans",
    order = 200,
    title = translateHubText("UI_PNC_DebugHub_NPCMonitor_Title", "NPC Runtime Monitor"),
    description = translateHubText("UI_PNC_DebugHub_NPCMonitor_Description",
        "Inspect NPC lifecycle, authority, presence, combat, and runtime bodies."),
    available = function()
        return PNC
            and PNC.NPCMonitor
            and PNC.NPCMonitor.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.NPCMonitor.Toggle()
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.uniqueNPCs",
    source = "Project Hoomans",
    order = 201,
    title = translateHubText("UI_PNC_DebugHub_UniqueNPCRegistry_Title",
        "Unique NPC Registry"),
    description = translateHubText(
        "UI_PNC_DebugHub_UniqueNPCRegistry_Description",
        "Inspect one-time unique NPC definitions, lifecycle state, and location."),
    available = function()
        return PNC
            and PNC.UniqueNPCDebugUI
            and PNC.UniqueNPCDebugUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function() PNC.UniqueNPCDebugUI.Toggle() end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.uniqueNPCEditor",
    source = "Project Hoomans",
    order = 202,
    title = translateHubText("UI_PNC_DebugHub_UniqueNPCCreator_Title",
        "Unique NPC Editor"),
    description = translateHubText(
        "UI_PNC_DebugHub_UniqueNPCCreator_Description",
        "Create, preview, equip, and produce client-local unique NPC definitions."),
    available = function()
        return PNC
            and PNC.UniqueNPCEditorUI
            and PNC.UniqueNPCEditorUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function() PNC.UniqueNPCEditorUI.Toggle() end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.communities",
    source = "Project Hoomans",
    order = 230,
    title = translateHubText("UI_PNC_DebugHub_CommunityInspector_Title",
        "Community Inspector"),
    description = translateHubText(
        "UI_PNC_DebugHub_CommunityInspector_Description",
        "Inspect persistent communities, membership, anchors, capacity, and supplies."),
    available = function()
        return PNC
            and PNC.CommunityDebugUI
            and PNC.CommunityDebugUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.CommunityDebugUI.Toggle()
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.needs",
    source = "Project Hoomans",
    order = 225,
    title = translateHubText("UI_PNC_DebugHub_ColonistDebug_Title", "Colonist Needs Diagnostics"),
    description = translateHubText("UI_PNC_DebugHub_ColonistDebug_Description",
        "Inspect colonist needs and provision storage, then run targeted diagnostics."),
    available = function()
        return PNC and PNC.ColonistUI and PNC.ColonistUI.OpenDebug
            and PNC.Client and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function() PNC.ColonistUI.OpenDebug() end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.abstractDirector",
    source = "Project Hoomans",
    order = 226,
    title = translateHubText("UI_PNC_DebugHub_WorldDirector_Title",
        "Survivor World Director"),
    description = translateHubText("UI_PNC_DebugHub_WorldDirector_Description",
        "Inspect strategic groups, locations, traversal, occupancy, combat-profile caches, encounters, and scheduled jobs."),
    available = function()
        return PNC and PNC.DirectorDebugUI and PNC.DirectorDebugUI.Toggle
            and PNC.Client and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function() PNC.DirectorDebugUI.Toggle() end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.worldEffects",
    source = "Project Hoomans",
    order = 227,
    title = translateHubText("UI_PNC_DebugHub_WorldEffects_Title", "World Effect Queue"),
    description = translateHubText("UI_PNC_DebugHub_WorldEffects_Description",
        "Inspect durable world mutations waiting for loaded squares."),
    available = function()
        return PNC and PNC.WorldEffectDebugUI
            and PNC.WorldEffectDebugUI.Toggle
            and PNC.Client and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function() PNC.WorldEffectDebugUI.Toggle() end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.relationships",
    source = "Project Hoomans",
    order = 210,
    title = translateHubText("UI_PNC_DebugHub_RelationshipInspector_Title",
        "NPC Relationship Inspector"),
    description = translateHubText(
        "UI_PNC_DebugHub_RelationshipInspector_Description",
        "Inspect directed social data and trigger guarded test events."),
    available = function()
        return PNC
            and PNC.RelationshipDebugUI
            and PNC.RelationshipDebugUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.RelationshipDebugUI.Toggle()
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.knowledge",
    source = "Project Hoomans",
    order = 211,
    title = translateHubText("UI_PNC_DebugHub_KnowledgeLab_Title",
        "NPC Knowledge Inspector"),
    description = translateHubText("UI_PNC_DebugHub_KnowledgeLab_Description",
        "Compare NPC truth with one character's discovered notes and evidence."),
    available = function()
        return PNC and PNC.KnowledgeDebugUI and PNC.KnowledgeDebugUI.Open
            and PNC.Client and PNC.Client.CanUseDebug and PNC.Client.CanUseDebug()
    end,
    action = function()
        local roster = PNC.Network and PNC.Network.ClientState and PNC.Network.ClientState.debugRoster or {}
        local npcID = roster[1] and roster[1].id or nil
        if not npcID then
            for id in pairs(PNC.Network and PNC.Network.ClientState
                and PNC.Network.ClientState.snapshots or {}) do
                npcID = id
                break
            end
        end
        if npcID then PNC.KnowledgeDebugUI.Open(npcID) end
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.worldKnowledge",
    source = "Project Hoomans",
    order = 211.5,
    title = translateHubText("UI_PNC_DebugHub_WorldKnowledge_Title",
        "World Knowledge Inspector"),
    description = translateHubText(
        "UI_PNC_DebugHub_WorldKnowledge_Description",
        "Traverse authoritative facts, actor knowledge, gossip ranking, and propagation traces."),
    available = function()
        return PNC and PNC.WorldKnowledgeDebugUI
            and PNC.WorldKnowledgeDebugUI.Open
            and PNC.Client and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        if PNC.WorldKnowledgeDebugUI
            and PNC.WorldKnowledgeDebugUI.Open
        then
            PNC.WorldKnowledgeDebugUI.Open()
        end
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.npcTraits",
    source = "Project Hoomans",
    order = 212,
    title = translateHubText("UI_PNC_DebugHub_NPCTraitRegistry_Title",
        "NPC Trait Registry"),
    description = translateHubText(
        "UI_PNC_DebugHub_NPCTraitRegistry_Description",
        "Inspect every registered NPC trait and its composed effects."),
    available = function()
        return PNC and PNC.NPCTraitDebugUI
            and PNC.NPCTraitDebugUI.Toggle
            and PNC.Client and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function() PNC.NPCTraitDebugUI.Toggle() end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.factions",
    source = "Project Hoomans",
    order = 220,
    title = translateHubText("UI_PNC_DebugHub_FactionInspector_Title",
        "Faction Inspector"),
    description = translateHubText(
        "UI_PNC_DebugHub_FactionInspector_Description",
        "Inspect persistent organizations, affiliations, roles, ranks, and leadership."),
    available = function()
        return PNC
            and PNC.FactionDebugUI
            and PNC.FactionDebugUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.FactionDebugUI.Toggle()
    end,
})

PsychopatzCore.DebugHub.RegisterTool({
    id = "pnc.unifiedAI",
    source = "Project Hoomans",
    order = 205,
    title = translateHubText("UI_PNC_DebugHub_UnifiedAI_Title",
        "Unified AI & Cone Debug Lab"),
    description = translateHubText(
        "UI_PNC_DebugHub_UnifiedAI_Description",
        "Inspect live perception cones, clues, agitation, autonomy, claims, and dialogue micro-beats, and trigger live test events."),
    available = function()
        return PNC
            and PNC.UnifiedAIDebugUI
            and PNC.UnifiedAIDebugUI.Toggle
            and PNC.Client
            and PNC.Client.CanUseDebug
            and PNC.Client.CanUseDebug()
    end,
    action = function()
        PNC.UnifiedAIDebugUI.Toggle()
    end,
})

-- Project Hoomans settings belong to the standard in-game settings registry.
-- Remove old debug-hub launchers as well when this file is hot-reloaded.
if PsychopatzCore.DebugHub.UnregisterTool then
    PsychopatzCore.DebugHub.UnregisterTool("pnc.settings")
    PsychopatzCore.DebugHub.UnregisterTool("pnc.communityOverlay")
    PsychopatzCore.DebugHub.UnregisterTool("pnc.factionOverlay")
end
